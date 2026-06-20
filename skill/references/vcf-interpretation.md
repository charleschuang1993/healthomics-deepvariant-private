# VCF interpretation & quality

After the run completes, download and analyze the VCF. These commands use grep/awk so they
work even without bcftools.

```bash
aws s3 cp s3://YOUR_BUCKET/deepvariant-output/RUN_ID/out/outputVcf/PREFIX.deepvariant.vcf ./
```

## Total records vs real variants

A DeepVariant VCF includes `RefCall` rows (positions checked but found matching the reference,
genotype `./.`). These are NOT real variants. The real variants are `FILTER == PASS`.

```bash
grep -vc "^#" FILE.vcf                                   # all records (incl. RefCall)
grep -v "^#" FILE.vcf | awk '$7=="PASS"' | wc -l         # real PASS variants
```

For ~57× WGS, expect ~4–5 million PASS variants.

## Quality stats (SNP/indel, Ti/Tv, het/hom) in one pass

```bash
grep -v "^#" FILE.vcf | awk '$7=="PASS" {
  ref=$4; alt=$5;
  if (length(ref)==1 && length(alt)==1) {
    snp++;
    pair=ref alt;
    if (pair=="AG"||pair=="GA"||pair=="CT"||pair=="TC") ti++; else tv++;
  } else indel++;
  split($10,g,":");
  if (g[1]=="0/1"||g[1]=="1/0") het++; else if (g[1]=="1/1") hom++;
}
END {
  printf "SNP: %d\nIndel: %d\nTi/Tv: %.3f\nHet: %d\nHom: %d\nHet/Hom: %.3f\n",
         snp, indel, ti/tv, het, hom, het/hom;
}'
```

Interpretation:

- **SNP : Indel ≈ 4–5 : 1** (most variants are SNPs).
- **Ti/Tv ≈ 2.0–2.1** for WGS — the key quality indicator. False positives are random and
  drag Ti/Tv toward 0.5, so ~2.0 means the variants are overwhelmingly real. This is the
  single best sanity check that the pipeline produced trustworthy results.
- **Het/Hom ≈ 1.3–2.0** typically. A lower value can reflect **ancestry** (a non-European
  sample vs the European-biased GRCh38 reference shows more homozygous differences) rather
  than a quality problem.

## Chromosomal sex determination (XX vs XY)

A VCF reveals chromosomal sex from the sex chromosomes. Principle: males (XY) have one X, so X
shows almost no heterozygous calls and chrY has real variants; females (XX) have two X's, so X
shows a normal heterozygous fraction and chrY is near-empty.

```bash
# chrY PASS variant count
grep -v "^#" FILE.vcf | awk '$1=="chrY" && $7=="PASS"' | wc -l

# chrX het/hom
grep -v "^#" FILE.vcf | awk '$1=="chrX" && $7=="PASS" {
  split($10,g,":");
  if (g[1]=="0/1"||g[1]=="1/0") het++; else if (g[1]=="1/1") hom++;
}
END { printf "chrX Het: %d  Hom: %d  Het/Hom: %.3f\n", het, hom, (hom>0?het/hom:0); }'
```

Read it as:

- **chrY in the hundreds–thousands AND chrX Het/Hom very low (e.g. <0.2)** → male (XY).
- **chrY near 0 AND chrX Het/Hom normal (~1.0+, like the autosomes)** → female (XX).

This is chromosomal/biological sex (sex-chromosome composition), distinct from gender identity.
Rare sex-chromosome aneuploidies (XXY, XYY, etc.) show atypical patterns; assume the standard
read first.

## Framing for the user

When reporting medical-adjacent findings, give the factual numbers and what they typically
indicate, but do not diagnose. For specific health/pharmacogenomic genes, the user should
consult a clinician or genetic counselor — annotation (VEP/SnpEff) is the next step
("tertiary analysis") but interpretation of clinical significance is a professional's job.
