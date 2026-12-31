<p align="center">
  <img src="docs/assets/logo.svg" alt="Fang, the four-winged MutantKit osprey with twin blue eyes" height="200">
</p>

<h1 align="center">MutantKit</h1>

<p align="center">
  <b>Mutation testing for any language and any test tool.</b><br>
  One engine, written in <a href="https://www.ospreylang.dev/">Osprey</a>. Languages and test tools plug in.
</p>

<p align="center">
  <a href="https://nimblesite.github.io/mutantkit/"><b>Website</b></a> ·
  <a href="docs/specs/framework.md">Spec</a> ·
  <a href="docs/specs/research.md">Research</a> ·
  <a href="docs/models/mutation.td">Model</a> ·
  <a href="docs/plans/framework.md">Plan</a> ·
  <a href="docs/design/README.md">Design system</a>
</p>

<h2>Find bullshit proofs and tests</h2>

<p>⛔ <b>MutantKit still fails at its task.</b> 6 of an auditor’s 11 attacks on the CI job that runs it on Osprey’s proofs came out green, an <code>x = x</code> fake among them: <a href="docs/specs/proofs.md#-mutantkit-still-fails-at-its-task-prover-status">what gets through</a>.</p>

<p><b>MutantKit isn’t just normal mutation testing. It’s an industrial strength bullshit-verification CRUSHING MACHINE!!!</b></p>

<p>That is what it is for. It is not there yet. What a run has shown, and nothing else:</p>

<table>
  <tr><th>Kind of fake</th><th>Status</th></tr>
  <tr><td>Says nothing (<code>x = x</code>), in Lean</td><td>CAUGHT</td></tr>
  <tr><td>Survives junk code, one function or several together, in Lean</td><td>CAUGHT</td></tr>
  <tr><td>Holds only for picked or small inputs</td><td>NOT CAUGHT on a real proof yet; planted ones are</td></tr>
  <tr><td>Assumes what the code never checks</td><td>NOT CAUGHT on a real proof yet; planted ones are</td></tr>
  <tr><td>Just repeats the code</td><td>NOT CAUGHT on a real proof yet; planted ones are, disguised ones are not</td></tr>
  <tr><td>The fifteen proofs Osprey withdrew</td><td>15 of 15 CAUGHT (<code>scripts/check-crusher.sh</code>)</td></tr>
  <tr><td>Unit tests that cannot fail</td><td>NOT CAUGHT</td></tr>
</table>

<p>A row turns to CAUGHT only with a real example, the command, MutantKit's output and a CI test that repeats it: <a href="docs/plans/crusher-checklist.md">the checklist</a>. A proof of <code>x = x</code> checks. A test of <code>expect(true)</code> is green. Both pass while they enforce nothing, and neither the prover nor the test runner will tell you. One question does: break the code, and does the check fail? The goal is zero bullshit proofs in the proof score and zero bullshit tests in coverage; mutation testing is the evidence. The <a href="docs/specs/proofs.md">spec</a> says how, with the research behind each rule; most of the proof half is <a href="docs/plans/proofs.md">planned</a>, not built.</p>

<h2>What this is</h2>

<p>Mutation testing changes your code in small ways, one at a time, and runs your tests against each change. A change your tests do not notice is a hole in your tests. Coverage tells you a line ran; a mutation score tells you a wrong version of that line would have been caught.</p>

<p>Every mutation tool today is built for one language. MutantKit separates the three things such a tool does, so that each is written once:</p>

<table>
  <tr>
    <td width="33%" valign="top"><b>🧬 Generators</b><br>Know the syntax of a language and say where code could be wrong. A new language is one small generator over that language's own parser, not a new tool.</td>
    <td width="33%" valign="top"><b>🧪 Runners</b><br>Know how one kind of project is built and tested: <code>dart test</code>, <code>osprey test</code>, or any command.</td>
    <td width="33%" valign="top"><b>⚙️ The engine</b><br>Knows neither. It schedules, isolates, times out, scores and reports, the same way for every language.</td>
  </tr>
</table>

<p>A generator and a runner are chosen independently, so the same Dart generator tests a project run by the Dart SDK and a project compiled by Osprey's Dart flavor.</p>

<h2>Status</h2>

<p><b>Mutants are generated, run and reported — all in Osprey.</b> Four example generators in Osprey prove the contract on unrelated languages using each language's own parser (<a href="docs/specs/framework.md">the specification</a>, <i>How a generator reads code</i>): <code>mutantkit-c</code> (<a href="docs/specs/generator-c.md">Rank 1</a>) calls <code>libclang</code> in process with C type information, <code>mutantkit-ospreyast</code> mutates Osprey's default (<code>.osp</code>) and ML (<code>.ospml</code>) flavors through <code>osprey --ast-json</code>, and <code>mutantkit-python</code> mutates Python through the project interpreter's <code>ast</code> module, and <code>mutantkit-antt</code> (<a href="docs/specs/generator-antt.md">spec</a>) breaks code that AnTT proofs speak about. Nothing in this repository parses Dart (Dart's generator moves to <code>dart_mutant</code> on the Dart SDK's analyzer). The Osprey engine checks untrusted paths and generator replies, lists every mutant and skip (<code>mutantkit list</code>), copies a project into a scratch workspace to apply a mutant and restore it, runs every build, test and generator command directly through Osprey 0.51.2's non-shell <code>spawnArgv</code> and whole-tree <code>killProcess</code> across parallel workers (<code>mutantkit run</code>, with <code>--save-baseline</code> to preserve baseline test streams and artifacts for single-run CI), scores the outcomes, and writes and rebuilds the self-contained HTML report (<code>mutation-report.html</code>), the <a href="https://github.com/stryker-mutator/mutation-testing-elements">mutation-testing-elements</a> JSON (<code>mutation-report.json</code>, validated in CI against the pinned schema) and the terminal report from a run's event log (<code>mutantkit report</code>). Read the <a href="docs/specs/framework.md">framework spec</a>, the <a href="docs/models/mutation.td">data model</a>, the <a href="docs/specs/research.md">research it rests on</a> and the <a href="docs/plans/framework.md">plan</a>.</p>

<h2>Install it</h2>

<pre><code>brew install nimblesite/tap/mutantkit</code></pre>

<p>On Windows x64:</p>

<pre><code>scoop bucket add nimblesite https://github.com/Nimblesite/scoop-bucket
scoop install nimblesite/mutantkit</code></pre>

<p>Either one installs <code>mutantkit</code>, <code>mutantkit-python</code>, <code>mutantkit-ospreyast</code> and <code>mutantkit-antt</code>, on macOS arm64, Linux x64 or Windows x64. Linux needs glibc 2.38 or newer, such as Ubuntu 24.04. On Windows, run MutantKit from Git Bash or MSYS2: it uses their <code>find</code>, <code>cp</code>, <code>stat</code>, <code>realpath</code>, <code>touch</code>, <code>cksum</code> and <code>perl</code>. Each <a href="https://github.com/Nimblesite/mutantkit/releases">release</a> has the same programs and a signed <code>SHA256SUMS</code>. <code>mutantkit-c</code> needs <code>libclang</code>, so you build it from source.</p>

<h2>Use it</h2>

<p>One command: the engine starts the generator, copies the project, proves the tests pass side by side, runs every mutant across the workers and prints the survivors. Here it runs on the repository's Python conformance fixture (<code>tests/fixtures/conform/python/project</code>) with the Osprey Python generator (built from <code>src/osprey/packages/generator-python/cli</code>):</p>

<pre><code>mutantkit run tests/fixtures/conform/python/project run-folder python .py \
  --exclude 'test_*.py' \
  --generator mutantkit-python \
  --build python3 -I -m py_compile calc.py test_calc.py \
  --test sh test.sh

Survivors (3):
  SURVIVED calc.py:2:14 core/relational.boundary: `&lt;` -&gt; `&lt;=`
  SURVIVED calc.py:4:14 core/relational.boundary: `&gt;` -&gt; `&gt;=`
  SURVIVED calc.py:10:16 core/relational.boundary: `&gt;=` -&gt; `&gt;`
MutantKit: 11 mutants in 1 file: 8 killed, 0 timeout, 3 survived, 0 no coverage, 0 undecided, 0 compile error, 0 runtime error, 0 ignored
Mutation score 72.7% (covered 72.7%)
Reports: run-folder/mutation-report.html, run-folder/mutation-report.json</code></pre>

<p>Open <code>run-folder/mutation-report.html</code> in any browser for the offline self-contained HTML report (survivors first, both scores, per-file totals, and every file's source with every mutant at its line). <code>--build</code> must be the real compiler or syntax check, so a mutant that does not compile is a compile error and never a kill. For C code the generator is <code>mutantkit-c</code> (built from <code>src/osprey/packages/generator-c/cli</code>); for Osprey code it is <code>mutantkit-ospreyast --compiler osprey</code> (built from <code>src/osprey/packages/generator-osprey/cli</code>). <code>mutantkit list</code> shows the mutants without running them; <code>mutantkit report run-folder</code> rebuilds both reports and prints a finished run again.</p>

<h3>Proofs</h3>

<p>Two more commands put proofs in front of the tests (<a href="docs/specs/proofs.md">spec</a>). A Lean generator and checker are <a href="docs/plans/proofs.md">planned</a>; until then the commands are yours to supply.</p>

<pre><code>mutantkit run &lt;project&gt; run-folder &lt;language&gt; &lt;suffix&gt; \
  --generator &lt;generator&gt; \
  --build &lt;build&gt; \
  --prove &lt;check the proofs&gt; --refute &lt;find an input that makes a statement false&gt; \
  --test &lt;run the tests&gt;</code></pre>

<ul>
<li><b>Each mutant meets the proofs before the tests.</b> A mutant a proof kills never reaches the tests.</li>
<li><b>Only a counterexample kills.</b> A proof that merely stops checking is <code>undecided</code>: it is not a kill and it is outside the score.</li>
</ul>

<h3>Is this test or proof a fake?</h3>

<p>The fake check is a mode of its own. It makes no mutants, gives no score, and never runs as part of a mutation run. Name one test or one proof, and it answers <code>REAL</code>, <code>FAKE</code> or <code>UNDECIDED</code> and says why (exit code 0, 1 or 2).</p>

<pre><code># A test: does it still pass when the code is taken away?
mutantkit fake-check &lt;project&gt; "&lt;test name&gt;" \
  --build &lt;build&gt; \
  --take-away &lt;make the code do nothing useful, and still build&gt; \
  --check &lt;run the test&gt;

# A Lean proof: ask the Lean check from the release (macOS arm64 or Linux x64), by its full path
mutantkit fake-check &lt;project&gt; &lt;Theorem.name&gt; \
  --judge /opt/mutantkit-crush/crush.sh &lt;Proofs&gt; &lt;Code&gt;=&lt;Code.lean&gt; --source &lt;Proofs.lean&gt;</code></pre>

<pre><code>FAKE asserts_true: it still passes when the code is taken away
FAKE Fees.fee_is_fee: it only repeats the code</code></pre>

<h2>Where it is going</h2>

<table>
  <tr><th>Project</th><th>Becomes</th></tr>
  <tr><td><a href="https://github.com/Nimblesite/dart_mutant">dart_mutant</a></td><td>MutantKit's Dart preset under its own name: a Dart generator on the Dart SDK's own analyzer, and the <code>dart-test</code>, <code>flutter-test</code> or <code>osprey-test</code> runner</td></tr>
  <tr><td><a href="https://github.com/Nimblesite/osprey">Osprey</a></td><td><code>osprey mutate</code>: a generator over the compiler's own syntax tree, covering every flavor, with the <code>osprey-test</code> runner</td></tr>
  <tr><td>Your language</td><td>A generator over your language's own parser and, if you want speed, a runner. Until then the <code>command</code> runner works with any test command</td></tr>
</table>

<p><b>MutantKit is written in Osprey. Rust is banned.</b> Zero Rust remains in this repository: every package, generator and CLI lives under <code>src/osprey/</code>, and <code>make _lint</code> rejects any <code>.rs</code> or <code>Cargo.toml</code> file. See <a href="docs/specs/framework.md">the specification</a>, <i>Osprey only</i>.</p>

<h2>What it promises</h2>

<ul>
  <li><b>Your source tree is never written.</b> Mutants are applied in scratch copies.</li>
  <li><b>A tooling failure is never a kill.</b> A crash, a full disk or a lost plugin is reported as an error and kept out of the score.</li>
  <li><b>Load is never a kill.</b> A timeout or crash seen while mutants ran side by side is judged again alone, so <code>--jobs 1</code> and <code>--jobs N</code> give the same verdicts.</li>
  <li><b>The rules are specified as Lean mirrors.</b> The score, deadline, load and splice rules are checked by Lean in CI as mirrors in <a href="proofs/MutantKit.lean">proofs/</a> alongside end-to-end engine tests (explanatory until <code>osprey prove check</code> links proofs directly to the Osprey engine).</li>
  <li><b>Runs are repeatable.</b> Sampling is seeded, order is fixed, and the report records every setting the score depends on.</li>
  <li><b>Reports open in existing tools.</b> The canonical output is the <a href="https://github.com/stryker-mutator/mutation-testing-elements">mutation-testing-elements</a> schema.</li>
  <li><b>Every design decision cites its evidence.</b> See <a href="docs/specs/research.md">the research</a>: 51 papers, from 1973 to 2026.</li>
</ul>

<h2>Working here</h2>

<table>
  <tr><th>Command</th><th>What it does</th></tr>
  <tr><td><code>make _lint</code></td><td>Links, spec IDs, the model, neutrality, the Rust ban, pins, duplication, the pinned elements schema, shell, Python and workflows. Needs <code>python3</code>, <code>node</code> and <a href="https://docs.astral.sh/uv/">uv</a></td></tr>
  <tr><td><code>make _models</code></td><td>Regenerate the Osprey model code from <code>docs/models/mutation.td</code></td></tr>
  <tr><td><code>make _ci</code></td><td>Everything CI runs: lint, proofs, build, Osprey and round-trip conformance tests, and the coverage gate. Osprey, Lean and deslop install themselves at the versions in <code>scripts/pins</code></td></tr>
  <tr><td><code>make _help</code></td><td>Every target</td></tr>
</table>

<h2>Licence</h2>

<p>MutantKit is an independent project. Portions of the HTML report and migrated design originate from <a href="https://github.com/Nimblesite/dart_mutant">dart_mutant</a>; see <a href="NOTICE.md">NOTICE.md</a> for attributions. Stryker, PIT, cargo-mutants and the other tools named in the research are the work of their own authors and are cited, not copied.</p>

<hr>
<p align="center">
  © 2025–2026 <a href="https://www.nimblesite.co/">NIMBLESITE PTY LTD</a>, Australia ·
  <a href="https://github.com/Nimblesite/osprey">Osprey on GitHub</a> ·
  <a href="LICENSE">MIT licence</a>
</p>
