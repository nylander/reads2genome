/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    VALIDATE INPUTS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

def summary_params = NfcoreSchema.paramsSummaryMap(workflow, params)

// Check input path parameters to see if they exist
def checkPathParamList = []
for (param in checkPathParamList) { if (param) { file(param, checkIfExists: true) } }

// check mandatory parameters
if (params.input) { ch_input = file(params.input) } else { exit 1, 'Input samplesheet not specified!' }


/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    CONFIG FILES
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
multiqc_configs                       = [file("$projectDir/assets/illumina_multiqc_config.yml", checkIfExists: true)] + (params.multiqc_config ? [file(params.multiqc_config, checkIfExists: true)] : [])
multiqc_logo                          = params.multiqc_logo ? file(params.multiqc_logo, checkIfExists: true) : []
ch_multiqc_custom_methods_description = params.multiqc_methods_description ? file(params.multiqc_methods_description, checkIfExists: true) : file("$projectDir/assets/methods_description_template.yml", checkIfExists: true)

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT LOCAL MODULES/SUBWORKFLOWS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
include { INPUT_CHECK                                       } from '../subworkflows/local/input_check'
include { MAPPING                                           } from '../subworkflows/local/mapping'
/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT NF-CORE MODULES/SUBWORKFLOWS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
include { FASTP                                             } from '../modules/nf-core/fastp/main'
include { SPADES                                            } from '../modules/nf-core/spades/main'
include { BUSCO_BUSCO                                       } from '../modules/nf-core/busco/busco/main'
include { QUAST                                             } from '../modules/nf-core/quast/main'
include { CUSTOM_DUMPSOFTWAREVERSIONS                       } from '../modules/nf-core/custom/dumpsoftwareversions/main'
include { MULTIQC                                           } from '../modules/nf-core/multiqc/main'
/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    RUN MAIN WORKFLOW
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

// Info required for completion email and summary
def multiqc_report = []

workflow ILLUMINA {
    ch_versions = Channel.empty()

    // input check
    INPUT_CHECK (
        ch_input
    )
    ch_versions = ch_versions.mix(INPUT_CHECK.out.versions)
    ch_reads = INPUT_CHECK.out.reads

    // adapter removal and QC
    FASTP (
        ch_reads.map { meta, reads -> [ meta, reads, [] ] },
        false,
        params.fastp_save_trimmed_fail,
        false
    )
    ch_qced_reads = FASTP.out.reads
    ch_versions = ch_versions.mix(FASTP.out.versions_fastp.map { process, tool, version -> "\"${process}\":\n    ${tool}: ${version}\n" })

    // assembly
    SPADES (
        ch_qced_reads.map { meta, reads -> [ meta, reads, [], [] ] },
        [],
        []
    )
    ch_assemblies = SPADES.out.contigs
    ch_versions = ch_versions.mix(SPADES.out.versions_spades.map { process, tool, version -> "\"${process}\":\n    ${tool}: ${version}\n" })

    // QUAST on assemblies
    QUAST (
        ch_assemblies,
        [[:], []],
        [[:], []]
    )
    ch_versions = ch_versions.mix(QUAST.out.versions_quast.map { process, tool, version -> "\"${process}\":\n    ${tool}: ${version}\n" })

    // BUSCO check
    BUSCO_BUSCO (
        ch_assemblies,
        params.mode,
        params.lineage,
        [],
        [],
        false
    )
    ch_versions = ch_versions.mix(BUSCO_BUSCO.out.versions_busco.map { process, tool, version -> "\"${process}\":\n    ${tool}: ${version}\n" })
    BUSCO_BUSCO.out.batch_summary_failed.mix(BUSCO_BUSCO.out.batch_summary_no_genes)
        .subscribe { meta, summary -> error("BUSCO failed for ${meta.id}; see ${summary}:\n${summary.text}") }

    // map reads to assembly
    MAPPING(
        ch_assemblies,
        ch_reads
    )
    ch_versions = ch_versions.mix(MAPPING.out.versions)

    // dump software versions
    CUSTOM_DUMPSOFTWAREVERSIONS (
        ch_versions.unique().collectFile(name: 'collated_versions.yml')
    )

    // multiqc reporting
    workflow_summary = WorkflowReads2Genome.paramsSummaryMultiqc(workflow, summary_params)
    ch_workflow_summary = Channel.value(workflow_summary)

    ch_multiqc_files = Channel.empty()
    ch_multiqc_files = ch_multiqc_files.mix(ch_workflow_summary.collectFile(name: 'workflow_summary_mqc.yaml'))
    ch_multiqc_files = ch_multiqc_files.mix(CUSTOM_DUMPSOFTWAREVERSIONS.out.mqc_yml.collect())
    ch_multiqc_files = ch_multiqc_files.mix(FASTP.out.json.collect{it[1]}.ifEmpty([]))
    ch_multiqc_files = ch_multiqc_files.mix(BUSCO_BUSCO.out.short_summaries_txt.collect{it[1]}.ifEmpty([]))
    ch_multiqc_files = ch_multiqc_files.mix(QUAST.out.results.collect{it[1]}.ifEmpty([]))
    ch_multiqc_files = ch_multiqc_files.mix(MAPPING.out.ch_stats.collect().ifEmpty([]))

    MULTIQC(
        ch_multiqc_files.collect().map { files -> [[id: 'multiqc'], files, multiqc_configs, multiqc_logo, [], []] }
    )
    multiqc_report = MULTIQC.out.report.map { meta, report -> report }.toList()

}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    COMPLETION EMAIL AND SUMMARY
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow.onComplete {
    if ((params.email || params.email_on_fail) && params.from_email) {
        def email_params = NfcoreTemplate.get_email_params(workflow, params, summary_params, projectDir, log, multiqc_report)

        // PSA 1: this is a mild hack, because sendMail does not work with S3 URIs.
        // First, we attempt to send our email regularly. If email_params.mqcFile is
        // a local file path (ie you're running this pipeline on an HPC or locally),
        // this will succeed. If it refers to an S3 object, this would fail.
        // When it fails, we can forgo the main body of the email (mostly pipeline metadata)
        // and try make MultiQC HTML (which already has some of the metadata), the
        // body of our email.

        // PSA 2: On Tower, using Fusion mounts could circumvent this issue.

        try {
            // Send email using Nextflow's built-in emailer:
            // https://www.nextflow.io/docs/latest/mail.html#advanced-mail
            sendMail (
                from: params.from_email,
                to: email_params.to,
                subject: email_params.subject,
                body: email_params.email_html,
                attach: email_params.mqcFile
            )
        } catch (Exception e) {
            sendMail (
                from: params.from_email,
                to: email_params.to,
                subject: email_params.subject,
                body: email_params.mqcFile.text
            )
        }
    }
    NfcoreTemplate.summary(workflow, params, log)
    if (params.hook_url) {
        NfcoreTemplate.adaptivecard(workflow, params, summary_params, projectDir, log)
    }
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    THE END
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
