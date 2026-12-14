// Mapping subworkflow to map reads against the assembled reference genome and get mapping stats with samtools

include { MINIMAP2_INDEX                } from '../../modules/nf-core/minimap2/index/main'
include { MINIMAP2_ALIGN                } from '../../modules/nf-core/minimap2/align/main'
include { SAMTOOLS_STATS                } from '../../modules/nf-core/samtools/stats/main'

workflow MAPPING {
    take:
    assembly
    reads

    main:
    ch_versions = Channel.empty()

    // build index
    MINIMAP2_INDEX(assembly)
    ch_versions = ch_versions.mix(MINIMAP2_INDEX.out.versions_minimap2.map { process, tool, version -> "\"${process}\":\n    ${tool}: ${version}\n" })
    ch_index = MINIMAP2_INDEX.out.index

    // match index to corresponding reads
    ch_mapping = ch_index.join(reads)
    ch_reads = ch_mapping.map { meta, index, fastq -> [ meta, fastq ] }
    ch_ref   = ch_mapping.map { meta, index, fastq -> [ meta, index ] }

    // align reads to index, output sorted and indexed BAM
    MINIMAP2_ALIGN(ch_reads, ch_ref, true, 'bai', false, false)
    ch_versions = ch_versions.mix(MINIMAP2_ALIGN.out.versions_minimap2.map { process, tool, version -> "\"${process}\":\n    ${tool}: ${version}\n" })
    ch_align_bam = MINIMAP2_ALIGN.out.bam.join(MINIMAP2_ALIGN.out.index)

    // get samtools stats
    ch_stats_input = ch_align_bam.join(assembly).multiMap { meta, bam, bai, fasta ->
        alignment: [meta, bam, bai]
        reference: [meta, fasta, []]
    }
    SAMTOOLS_STATS(ch_stats_input.alignment, ch_stats_input.reference)
    ch_stats = SAMTOOLS_STATS.out.stats.map { meta, stats -> stats }
    ch_versions = ch_versions.mix(SAMTOOLS_STATS.out.versions_samtools.map { process, tool, version -> "\"${process}\":\n    ${tool}: ${version}\n" })

    emit:
    ch_index
    ch_align_bam
    ch_stats
    versions = ch_versions
}
