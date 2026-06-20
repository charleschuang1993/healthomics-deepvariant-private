# Claude Skill: wgs-healthomics-deepvariant

A [Claude Skill](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview)
that packages this whole pipeline — every command, every pitfall, every quality check — into
something Claude can load automatically whenever someone asks for help with WGS on AWS
HealthOmics.

After installing it, you can say things like:

- *"I want to analyze a WGS sample on AWS"*
- *"My Ready2Run DeepVariant produced a 0-byte VCF, what now?"*
- *"Help me check the quality of this VCF and determine sex"*

…and Claude will walk you through the right phase of the pipeline, with all the gotchas in
this repo's `docs/troubleshooting.md` baked in as proactive warnings.

## Install in Claude.ai

1. **Prerequisite:** Settings → Capabilities → enable **Code Execution and File Creation**
   (Skills require it).
2. Download `wgs-healthomics-deepvariant.skill` (in this directory).
3. Claude.ai → profile → **Settings** → **Capabilities** → **Skills** → **Upload skill** →
   select the `.skill` file.
4. The skill appears under "Personal skills" with trigger `Slash command + auto`. Done — start
   a new conversation and ask anything WGS-on-HealthOmics related.

## Install in Claude Code

```bash
mkdir -p ~/.claude/skills
cp -r skill/ ~/.claude/skills/wgs-healthomics-deepvariant/
# or for project-scope: copy to <your-project>/.claude/skills/wgs-healthomics-deepvariant/
```

## What's inside

```
skill/
├── SKILL.md                            # when to trigger, big picture, 7 core principles
├── references/
│   ├── storage-and-import.md           # sequence store, FASTQ upload, read set import
│   ├── private-workflow.md             # NGC→ECR image, WDL, register, run
│   ├── monitoring-commands.md          # query/verify commands for every phase
│   ├── vcf-interpretation.md           # variant counts, Ti/Tv quality, sex determination
│   └── pitfalls.md                     # full error catalog with root causes and fixes
├── scripts/
│   ├── main.wdl                        # ready-to-use WDL (the <<< / >>> is intact)
│   └── parameter-template.json
└── wgs-healthomics-deepvariant.skill   # packaged version for upload to Claude.ai
```

## Edit & repackage

The skill is plain text — open any `.md` and edit. To repackage after changes:

```bash
# from a clone of github.com/anthropics/skills (the skill-creator tool)
python -m scripts.package_skill /path/to/this/repo/skill /path/to/output/dir
```

Or simply re-zip the `skill/` folder (the zip must contain the folder itself at the root, not
just its contents) and rename to `.skill`.

## Maintenance notes

AWS pricing, image tags (e.g. Parabricks `4.5.1-1`), and API surfaces evolve. When something
in the skill goes stale, update the relevant reference file and repackage. Everything is
markdown — no rebuild step beyond the zip.
