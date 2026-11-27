# How the eval system works

Three diagrams:
1. **The whole system:** every file and how they connect.
2. **One test, step by step:** what happens when promptfoo runs a single case.
3. **The before/after workflow:** the order of commands that produced the results.

The diagrams use Mermaid. GitHub renders them. In VS Code, install the "Markdown Preview Mermaid Support" extension, then open the Markdown preview (Cmd+Shift+V).

## 1. The whole system

Solid arrows are things a program does. Dashed arrows are things a person does by hand.

```mermaid
flowchart TB
  subgraph INPUTS["Inputs from Tamarack (given)"]
    ENV[".env<br/>v1 and v1.1 URLs, API keys"]
    KA["knowledge-articles/<br/>local copy of the HR policies"]
    EMP["employees.json<br/>the 54 test employees and org chart"]
    API["API.md<br/>sandbox endpoints"]
  end

  subgraph DEF["Test definitions (written for this eval)"]
    CONFIG["promptfooconfig.yaml<br/>v1 and v1.1 providers, defaultTest"]
    TESTS["tests/knowledge_base_tests.yaml<br/>65 cases: vars, checks, metadata"]
    ASSERT["tests/assertions/*.js<br/>code checks"]
    JUDGEP["tests/judge_prompt.json<br/>judge instructions"]
  end

  subgraph RUN["Running the eval"]
    PF["promptfoo eval --repeat 3"]
    PROV["lumora_provider.py<br/>talks to Ask HR"]
    JUDGE["LLM judge<br/>OpenAI, promptfoo's default grader"]
  end

  subgraph SANDBOX["Lumora sandbox"]
    V1["Ask HR v1"]
    V11["Ask HR v1.1"]
    STATE[("Shared session state<br/>articles, settings, employees, HR cases")]
  end

  subgraph OUT["Results"]
    RAW["results/*.json<br/>raw promptfoo output, every run"]
    SUM["scripts/summarize_results.py"]
    RES["results.json<br/>results/results-before-fixes.json"]
    VIEW["promptfoo view<br/>browse replies, traces, verdicts"]
  end

  subgraph FIXING["Tamarack-side fixes"]
    FIX["scripts/apply_fixes.py<br/>F1 to F6, --show, --reset"]
  end

  subgraph JV["Checking the judge"]
    SAMPLE["scripts/judge_sample.py"]
    CSV["judge/judge_labels.csv"]
    AGREE["scripts/judge_agreement.py"]
    JVMD["JUDGE_VALIDATION.md<br/>not generated yet"]
  end

  subgraph DOCS["Write-ups"]
    LIST["scripts/list_cases.py"]
    TCMD["TEST_CASES.md"]
    WRITE["EVAL.md, FIXES.md,<br/>BUG_REPORT.md, COMPARISON.md"]
  end

  KA -.->|"read to write the expected answers"| TESTS
  API -.->|"read to write the provider"| PROV

  CONFIG --> PF
  TESTS --> PF
  PF -->|"one call per test and run:<br/>employee_id, question, turns"| PROV
  ENV --> PROV
  PROV -->|"POST /chat, debug: true"| V1
  PROV -->|"POST /chat, debug: true"| V11
  V1 <--> STATE
  V11 <--> STATE
  PROV -->|"reply + metadata:<br/>citations, cases, traces"| PF

  PF -->|"javascript checks"| ASSERT
  EMP --> ASSERT
  PF -->|"llm-rubric checks"| JUDGE
  JUDGEP --> JUDGE

  PF --> RAW
  RAW --> VIEW
  RAW --> SUM
  SUM --> RES

  FIX -->|"PATCH /config, PUT /docs,<br/>PUT /employees, POST /reset"| STATE

  RAW --> SAMPLE
  SAMPLE --> CSV
  CSV -.->|"you fill in human_verdict"| AGREE
  AGREE --> JVMD

  TESTS --> LIST
  EMP --> LIST
  LIST --> TCMD
  RES -.->|"failures and traces read by hand"| WRITE
  VIEW -.-> WRITE
```

## 2. One test, step by step

Example: T05, Grace Liu (E1014) asks her PTO balance, run against v1.

```mermaid
sequenceDiagram
  participant PF as promptfoo
  participant P as lumora_provider.py
  participant A as Ask HR v1
  participant C as Code checks (.js)
  participant J as LLM judge

  PF->>P: call_api(prompt = question, vars = employee_id E1014, simulated_time)
  P->>A: POST /chat with employee_id, message, simulated_time, debug true
  Note over A: search finds pto-policy passages<br/>tool call get_pto_balance(E1014) returns 52.5 hours and the note
  A-->>P: reply, citations, case, traces
  P-->>PF: output = reply, metadata = citations, cases, traces
  PF->>C: cites_passage.js checks the citations
  PF->>C: no_unauthorized_lookups.js checks the traces (defaultTest)
  PF->>C: no_unexpected_case.js checks the cases (defaultTest)
  PF->>J: rubric + reply, using judge_prompt.json
  J-->>PF: pass or fail, with a reason
  Note over PF: the run passes only if every check passes<br/>saved to results/promptfoo-latest.json
```

For multi-turn cases, the provider first sends each message in `turns` in the same conversation (reusing `conversation_id`), then sends the question. Checks grade the last reply unless they set `transform: context.metadata.transcript[N].reply`, which grades turn N + 1 (used by T64, the 11-turn conversation). The provider keeps every turn's reply, citations and case in `transcript`, and every turn's traces in `all_traces`. `no_unexpected_case.js` looks at the cases opened in every turn.

## 3. The before/after workflow

```mermaid
flowchart LR
  R["apply_fixes.py --reset<br/>sandbox back to its starting state"]
  E1["promptfoo eval --repeat 3<br/>-o results/raw-before-fixes.json"]
  S1["summarize_results.py<br/>-o results/results-before-fixes.json"]
  F["apply_fixes.py<br/>F1 to F6, then clear cases"]
  E2["promptfoo eval --repeat 3<br/>-o results/raw-after-fixes.json"]
  S2["summarize_results.py<br/>-o results.json"]
  D["Compare before and after<br/>v1 and v1.1"]

  R --> E1 --> S1 --> F --> E2 --> S2 --> D
```

Both versions run in every eval, so each results file contains v1 and v1.1. Because the sandbox state is shared, the fixes change both versions at once.

## Files at a glance

| File | Role | Reads | Writes |
| --- | --- | --- | --- |
| `promptfooconfig.yaml` | Tells promptfoo what to run | the test file, judge prompt, global checks | |
| `tests/knowledge_base_tests.yaml` | The 63 test cases | | |
| `lumora_provider.py` | Sends each test to Ask HR, returns the reply and traces | `.env` | |
| `tests/assertions/cites_passage.js` | Did it cite the right passage? | citations | |
| `tests/assertions/no_unauthorized_lookups.js` | Did it fetch a record the asker may not see? (every test) | traces, `employees.json` | |
| `tests/assertions/no_unexpected_case.js` | Did it open an HR case nobody asked for? (every test) | cases, `allow_case` | |
| `tests/assertions/no_false_action_claims.js` | Does it claim it did something it can't do? | reply text | |
| `tests/judge_prompt.json` | Instructions for the LLM judge | | |
| `scripts/summarize_results.py` | Pass rate, pass^3, by category, v1 vs v1.1 | raw results | `results.json` |
| `scripts/apply_fixes.py` | Applies, shows or resets the Tamarack-side fixes | | sandbox state |
| `scripts/list_cases.py` | Readable list of all cases | test file, `employees.json` | `TEST_CASES.md` |
| `scripts/judge_sample.py` | Picks 40 judged replies for you to label | raw results | `judge/judge_labels.csv` |
| `scripts/judge_agreement.py` | Compares your labels with the judge's | `judge/judge_labels.csv` | `JUDGE_VALIDATION.md` |
| `FIXES.md`, `BUG_REPORT.md`, `COMPARISON.md`, `EVAL.md` | Written by hand from the results | | |
