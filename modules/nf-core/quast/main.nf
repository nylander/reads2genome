process QUAST {
    label 'process_medium'

    // modifies input and output directory handling

    conda "bioconda::quast=5.3.0 conda-forge::python=3.11"
    //container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
    //    'https://depot.galaxyproject.org/singularity/quast:5.2.0--py39pl5321h2add14b_1' :
    //    'biocontainers/quast:5.2.0--py39pl5321h2add14b_1' }"
    // Pin quast 5.3.0 to python 3.11
    container 'oras://community.wave.seqera.io/library/quast_python:0c0f319fb0e89e7a'

    input:
    path("*")

    output:
    path "QUAST/*", type: 'dir'     , emit: qc
    path '*.tsv'                    , emit: results
    path "versions.yml"             , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args   ?: ''
    prefix   = task.ext.prefix ?: 'quast'

    """
    quast.py \\
        --output-dir QUAST \\
        *.fasta.gz \\
        --threads $task.cpus \\
        $args

    ln -s QUAST/report.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        quast: \$(quast.py --version 2>&1 | sed -n 's/^QUAST v//p' | sed 's/ .*\$//')
    END_VERSIONS
    """
}
