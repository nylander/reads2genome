nextflow.enable.dsl = 2

include { QUAST } from '../modules/nf-core/quast/main'
include { MULTIQC } from '../modules/nf-core/multiqc/main'

workflow {
    assemblies = Channel.of(
        [[id: 'sample1'], file("${params.test_dir}/sample1.fasta", checkIfExists: true)],
        [[id: 'sample2'], file("${params.test_dir}/sample2.fasta", checkIfExists: true)]
    )
    QUAST(assemblies, [[:], []], [[:], []])

    QUAST.out.versions_quast
        .map { process, tool, version -> "\"${process}\":\n    ${tool}: ${version}\n" }
        .unique()
        .collectFile(name: 'collated_versions.yml')
        .map { versions ->
            assert versions.text == '"QUAST":\n    quast: 5.3.0\n'
            'QUAST_VERSION_OK'
        }.view()

    multiqc_files = QUAST.out.results.collect { it[1] }
    MULTIQC(multiqc_files.map { files -> [[id: 'multiqc'], files, [], [], [], []] })
    MULTIQC.out.report.map { meta, report -> 'MULTIQC_REPORT_OK' }.view()
}
