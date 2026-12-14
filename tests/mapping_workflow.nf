nextflow.enable.dsl = 2

include { MAPPING } from '../subworkflows/local/mapping'

workflow {
    assemblies = Channel.of(
        [[id: 'sample1'], file("${params.test_dir}/sample1.fasta", checkIfExists: true)],
        [[id: 'sample2'], file("${params.test_dir}/sample2.fasta", checkIfExists: true)]
    )
    reads = Channel.of(
        [[id: 'sample2'], file("${params.test_dir}/sample2.fastq", checkIfExists: true)],
        [[id: 'sample1'], file("${params.test_dir}/sample1.fastq", checkIfExists: true)]
    )

    MAPPING(assemblies, reads)

    MAPPING.out.ch_stats.collect().map { files ->
        assert files.collect { it.name }.sort() == ['sample1.stats', 'sample2.stats']
        assert files.every { it.text.trim() == it.baseName }
        'MAPPING_STATS_OK'
    }.view()

    MAPPING.out.versions.unique().collectFile(name: 'collated_versions.yml').map { versions ->
        def text = versions.text
        assert text.contains('"MAPPING:SAMTOOLS_STATS":\n    samtools: 1.25\n')
        assert text.contains('"MAPPING:MINIMAP2_INDEX":\n    minimap2: 2.30\n')
        assert text.contains('"MAPPING:MINIMAP2_ALIGN":\n    minimap2: 2.30\n')
        assert text.readLines().size() == 6
        'MAPPING_VERSIONS_OK'
    }.view()
}
