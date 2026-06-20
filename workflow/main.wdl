version 1.0

## Parabricks DeepVariant — BAM -> VCF (germline, WGS)
## For AWS HealthOmics private workflows on GPU (g5 / A10G).
## Reuses an existing coordinate-sorted, indexed BAM (no re-alignment).
##
## NOTE on the command block below: it MUST use a heredoc-style `command <<<` ... `>>>`.
## If you author this file by pasting into a shell heredoc (cat > main.wdl << 'EOF'),
## the triple `<<<` can collapse to a single `<` and the workflow will fail to register
## with "Unexpected token ... command <". Verify with:  grep -n 'command' main.wdl

workflow DeepVariantBam2Vcf {
  input {
    File   inputBam            # s3://.../sorted.bam
    File   inputBai            # s3://.../sorted.bam.bai
    File   referenceFasta      # s3://.../Homo_sapiens_assembly38.fasta
    File   referenceFai        # s3://.../Homo_sapiens_assembly38.fasta.fai
    String containerUri        # <ACCOUNT_ID>.dkr.ecr.<REGION>.amazonaws.com/parabricks:4.5.1-1
    String outputPrefix = "sample"
    Int    numGpus     = 4
    Int    taskCpus    = 48
    Int    taskMemGiB  = 180
  }

  call DeepVariant {
    input:
      inputBam       = inputBam,
      inputBai       = inputBai,
      referenceFasta = referenceFasta,
      referenceFai   = referenceFai,
      containerUri   = containerUri,
      outputPrefix   = outputPrefix,
      numGpus        = numGpus,
      taskCpus       = taskCpus,
      taskMemGiB     = taskMemGiB
  }

  output {
    File outputVcf = DeepVariant.outVcf
  }
}

task DeepVariant {
  input {
    File   inputBam
    File   inputBai
    File   referenceFasta
    File   referenceFai
    String containerUri
    String outputPrefix
    Int    numGpus
    Int    taskCpus
    Int    taskMemGiB
  }

  command <<<
    set -euo pipefail

    # Parabricks needs the .fai right next to the .fasta, and the .bai next to the .bam.
    # HealthOmics localizes each File input into its own directory, so co-locate them.
    ln -s ~{referenceFasta} ./ref.fasta
    ln -s ~{referenceFai}   ./ref.fasta.fai
    ln -s ~{inputBam}       ./input.bam
    ln -s ~{inputBai}       ./input.bam.bai

    pbrun deepvariant \
      --ref ./ref.fasta \
      --in-bam ./input.bam \
      --out-variants ~{outputPrefix}.deepvariant.vcf \
      --num-gpus ~{numGpus} \
      --mode shortread

    # Fail loudly if the VCF is empty. This guards against the silent 0-byte
    # failure mode seen with some prebuilt images (TensorRT engine mismatch).
    if [ ! -s "~{outputPrefix}.deepvariant.vcf" ]; then
      echo "ERROR: DeepVariant produced an empty VCF" >&2
      exit 1
    fi
  >>>

  runtime {
    container: containerUri
    cpu: taskCpus
    memory: "~{taskMemGiB} GiB"
    acceleratorType: "nvidia-tesla-a10g"
    acceleratorCount: numGpus
  }

  output {
    File outVcf = "~{outputPrefix}.deepvariant.vcf"
  }
}
