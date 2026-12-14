nextflow.enable.dsl = 2

include { BUSCO_BUSCO } from '../modules/nf-core/busco/busco/main'

workflow {
    BUSCO_BUSCO(
        Channel.of([[id: 'sample'], file("${params.test_dir}/sample.fasta", checkIfExists: true)]),
        params.mode,
        'bacteria_odb10',
        [],
        [],
        false
    )

    BUSCO_BUSCO.out.batch_summary_failed.mix(BUSCO_BUSCO.out.batch_summary_no_genes)
        .subscribe { meta, summary -> error("BUSCO failed for ${meta.id}; see ${summary}:\n${summary.text}") }

    BUSCO_BUSCO.out.versions_busco.map { process, tool, version ->
        assert [process, tool, version] == ['BUSCO_BUSCO', 'busco', '6.1.0']
        'BUSCO_VERSION_OK'
    }.view()
    BUSCO_BUSCO.out.short_summaries_txt.map { meta, summary ->
        assert meta.id == 'sample'
        assert summary.text.contains('BUSCO version is: 6.1.0')
        'BUSCO_SUMMARY_OK'
    }.view()
}
