## 5. Project Structure

```
SakuraAgent/
├── Docs/
│   ├── Architecture/             ← this plan
│   └── Decisions/                ← package choices, architecture notes
├── Contents/
│   ├── Features/
│   │   ├── ServiceStartup/       ← Ollama and model checks, update check, install console, Homebrew start prompt
│   │   ├── ModelRouting/         ← router + manual override
│   │   ├── Language/             ← detection, selector, bilingual title
│   │   ├── WebsiteHelper/        ← Wix guidance, plan import, page opener
│   │   ├── GeneralHelper/        ← everyday computer-task guidance
│   │   ├── FloatingChecklist/    ← always-on-top panel, hover guidance cards
│   │   ├── WebSearch/            ← search providers, coordinator, result sanitizing
│   │   └── HomeworkHelper/       ← Socratic guide + answer checker
│   ├── Models/                   ← data types (modes, routing decisions, plan items)
│   ├── Utilities/                ← process runner, logging
│   └── Views/                    ← shared views (mode dropdown, language picker, title)
├── Resources/                    ← assets, Localizable.xcstrings
├── Tests/                        ← mirrors Sources/
└── Scripts/                      ← build, test, package
```

# Coding standards

1. **mandatory** all file, class, variable, and function names must be descriptive for their functions.
  - exception: common language conventions like: for (i=0,i>1,i++)
2. document inline what the code is suppsed to do.
3. whenver possible, community pacakges should be searched and used over writing your own version.
4. when executing a planning document, make sure to check off all the pieces that have been done in a checklist as you are coding.
5. always make tests for any code you touch.  90% coverage
6. when setting up a project make sure that the build, tests, and pacakge are included in the plan.

# planning standards

1. all plans should have a header with the descriptive title, status of the plan, and a checklist of items in the plan
2. all plans should have a summary, objective, and phase implmentation planned out.
3. all plans should be sorted into folders under the Doc/** folders.

