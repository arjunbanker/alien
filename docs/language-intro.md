<p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/alien-lang-banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="assets/alien-lang-banner-light.svg">
    <img src="assets/alien-lang-banner-light.svg" alt="Alien Language: Pure Native S-Expression Compiler" width="440">
  </picture>
</p>

# Alien Language Intro (**A**gent **L**anguage: **I**mmutable, **E**ffect-safe, **N**ative)

**A minimalist, speed-obsessed, memory-safe, formally verifiable native language designed for AI agents, with zero human syntax overhead.**

Alien compiles pure S-expression ASTs through one portable SSA compiler (**AIR**) to **10 targets** across **x86-64**, **AArch64**, and **WebAssembly (`wasm32`)** with no external assembler:

- **Native & portable outputs**:
  - Standalone, static, zero-libc Linux ELF64 executables by default; relocatable ELF64, Apple Silicon Mach-O 64, and Win64 COFF64 objects for Linux, macOS, iOS, Android, and Windows (with C-ABI FFI).
  - Final `.wasm` / WASI modules, strict W^X in-process JIT machine code, and kernel-checked **Lean 4** proofs.
- **Self-hosted toolchain**: the day-to-day toolchain (compiler, linker, optimizer, evaluator, renderer, formatter, native verifier, fuzzer, LSP, profiler, property tester, test suite) is self-hosted in Alien and needs **no `gcc`, no `as`/`ld`, no `libc`, and no Python**.

> **Related docs:** [Alien Stack Home](../README.md) · [Docs Index](README.md) · [Language Guide](language-guide.md) · [API Reference](api-reference.md)
> [CLI & Tooling](cli-and-tooling.md) · [Concurrency Guide](concurrency-guide.md) · [Verification & Security](verification-and-security.md) · [Benchmarks](benchmarks.md)

---

## Highlights

- **Fast Compilation & Native Speed**:
  - Compiles **19.3x-60.9x faster** than C `-O2` / Rust `-O` (~34 ms cold).
  - In steady-state runtime, `-O2` beats `rustc -O` by up to **5.61x**, Node.js by up to **8.61x**, Go by up to **2.95x**, and `gcc -O2` by up to **2.50x** ([benchmark charts](#benchmarks--visual-overview), [full benchmark tables](benchmarks.md)).
- **Zero Syntax Overhead & Lowest Token Cost**:
  - Pure S-expression ASTs eliminate parser ceremony and ownership boilerplate, using **1.5x-1.9x fewer LLM tokens** than Node.js, Go, Rust, and C11 (fewest of all 7 benchmarked languages, including Python).
  - Keeps cold compiles around **~34 ms** ([token & size charts](#benchmarks--visual-overview), [Benchmarks](benchmarks.md#7-token-efficiency-code--binary-footprint)).
- **Lock-Free Parallelism & Green Actors (`--acr`)**:
  - Offers zero-copy fork-join (`par-let`/`pmap`/`pfold`), distributed actors, and opt-in ACR networking (TLS 1.3, HTTP/1.1/2/3, QUIC, WebSocket, gRPC, Raft, CRDTs).
  - See the [Concurrency Guide](concurrency-guide.md), [six-language actor and HTTP/1.1 results](../bench/acr/conc_bench/README.md), and [four-language protocol and scale results](../bench/acr/proto_bench/README.md).
- **Built-In Formal Verification (Effortless Bug-Class Prevention)**:
  - Pure, immutable defaults deliver machine-checked prevention for broad bug classes (use-after-free, data races, integer overflow, out-of-bounds access, broken business invariants) across every possible input.
  - Ships with `0` static verification hazards, zero-dependency `--verify-native`, proof-carrying E-graph `--opt`, and automatic Lean 4 extraction with zero unproven assumptions.
  - See the [plain-English overview](#formal-verification-in-plain-english) and [real bugs caught by verification](verification-and-security.md#empirical-proof-real-bugs-caught-by-verification).
- **One Portable Compiler, 10 Targets, Zero External Assembler**:
  - Lowers user code and the runtime through **AIR** to **10 targets** across **x86-64**, **AArch64**, and **WebAssembly (`wasm32`)** (`0 libc` static Linux ELF64 executables, plus relocatable ELF64 / Mach-O 64 / COFF64 objects for Linux, macOS, iOS, Android, Windows, and `.wasm`/WASI modules).
  - Includes C-ABI FFI (`export-c`/`extern-c`), C99 headers, and mobile XCFramework/AAR builders ([Supported Targets](MULTI-TARGET.md#1-supported-targets--default-static-invariant), [AIR spec](AIR.md)).
- **Pure & Immutable by Default (Zero Data Races, Static Containment)**:
  - Strictly immutable values and [transitive capability tags](verification-and-security.md#5-static-effect--capability-system-caps--dyn) (`!io`, `!fs-ro`, `!fs`, `!net`, `!exec`, `!actors`, `!jit`, `!try`, `!ffi`) eliminate hidden-state and data-race bugs.
  - Enforces `--caps none` compile-time containment and unlocks GVN/BCE/FBIP optimizations ([why purity matters](#4-pure-by-default--static-capability-checking)).
- **Zero-Allocation Speed via Gradual-to-Strict Types & Affine `!T`**:
  - Dial checking per command from [`--no-typecheck`](cli-and-tooling.md#--no-typecheck-reference--compatibility) through gradual typing to [`--strict-types`](cli-and-tooling.md#--strict-types-reference--compatibility).
  - Supports generic ADTs, `(? T)` narrowing, closed `(or ...)`, `(tuple ...)`, `(future T)`, `(pid M)`, [`(vec T N)`](language-guide.md#length-indexed-vectors-vec-t-n), and effect-polymorphic [`!e`](language-guide.md#effect-parameterized-struct-data--type-e).
  - Catches type bugs statically while unlocking unboxed `f64`, AVX2/NEON SIMD, and zero-allocation FBIP in-place updates via affine [`!T`](language-guide.md#explicit-affine-unique-types-t) ([Language Guide](language-guide.md#data-types-generics-struct-data-and-match)).
- **Zero-Overhead Traits & Exact Numeric Types**:
  - Monomorphized `trait`/`impl` interfaces (`:super` supertraits, default methods, parameterized constructor impls) add zero vtables or runtime dispatch overhead ([Traits](language-guide.md#lightweight-traits--constrained-generics-trait-impl)).
  - `i64` (61-bit fixnum), `int` (arbitrary-precision exact integer), and `num` (exact + `f64`) eliminate silent integer overflow bugs ([Exact Numbers](language-guide.md#exact-numeric-types-int-num)).
- **Explicit 3-Layer Error Handling (Zero Unchecked Exceptions)**:
  - Replaces hidden exception paths with pure default lookups, typed [`Option`](../lib/result.aln#L19)/[`Result`](../lib/result.aln#L22) propagation, and isolated [`!try`](language-guide.md#layer-3-nestable-try-fault-boundaries-xa-try--actor-supervision) / actor supervision.
  - Keeps expected errors statically checked and unexpected faults contained ([Error Handling Model](language-guide.md#error-handling-model-rusterlang-3-layer-split)).
- **Human Code Review Views (9 Languages, Zero Dual-Source Drift)**:
  - Keep the repo 100% pure S-expressions for agents while rendering readable **Python**, **TypeScript**, **JavaScript**, **Rust**, **Go**, **Erlang**, **C++20**, **Swift**, or **Kotlin** (plus `compact` Alien) on demand (`alien-render --lang`).
  - Works in `git diff` or under [`docs/rendered/`](rendered/), with zero duplicate source files to maintain.
- **Hardened Sandboxing (2 Isolation Tiers, Bounded Fuel & Memory)**:
  - Run untrusted or agent-generated code with zero ambient authority via [Tier-1 in-process W^X, fuel, and memory limits](verification-and-security.md#tier-1-hardened-in-process-sandbox-xa-jit-sandbox--xa-jit-sandbox-stats----sandbox) (`--sandbox`).
  - Isolate higher-risk code inside [Tier-2 OS-isolated `seccomp-bpf` subprocesses](verification-and-security.md#tier-2-os-isolated-subprocess-sandbox-xa-jit-sandbox-isolated----safe-jit) (`--safe-jit`).
- **Self-Hosted, Zero-Dependency & Deterministic (`0 libc`, 16 Native Tools)**:
  - The entire 239-module compiler (`219` core + `20` opt-in ACR), all 16 native tools, and Alien-native dev tooling (LSP, flamegraph profiler, shrinking property tester, fuzzer, formatter, warm daemon) run with zero external runtime dependencies.
  - Every build certifies a **Stage-2 == Stage-3 fixed point**: the compiler compiles itself twice and both outputs are byte-identical ([what this means](#quickstart)).
- **Full Stack on One Language (`*`, `0` Core Bytes Added)**:
  - Opt-in modules extend Alien to embedded/distributed databases ([AlienDB](ALIEN-DB-GUIDE.md)), web servers and RPC ([AlienWeb](ALIEN-WEB-GUIDE.md)), native iOS/Android UI ([AlienTouch](TOUCH.md)), full-stack ML ([Alien-ML](ML-GUIDE.md)), and columnar analytics ([AlienDW](ALIEN-DW-GUIDE.md)).
  - Adds zero bytes to core Alien binaries that do not import them.

---

## Execution & Checking Tradeoff Continuum

Alien spans the full latency-vs-assurance spectrum in one language and runtime:

- **Fast scripting & warm daemon**:
  - Script runner [`alien-run`](../tools/xa_run.aln), [`--jit-aln`](cli-and-tooling.md#execution-flags---run----call----jit-aln), and optional [`--no-typecheck`](cli-and-tooling.md#--no-typecheck-reference--compatibility).
  - Warm daemon [`--fast`](cli-and-tooling.md#5-warm-af_unix-compile-daemon---daemon----fast---eval-fast) builds and [`--eval-fast`](cli-and-tooling.md#5-warm-af_unix-compile-daemon---daemon----fast---eval-fast) snippet RPC.
- **Compiled AOT binaries**: `-O1`/`-O2` optimization and [`--strict-types`](cli-and-tooling.md#--strict-types-reference--compatibility) static checking.
- **Verification & formal proofs**:
  - Proof-carrying [`--opt`](verification-and-security.md#4-proof-carrying-parallel-e-graph-optimizer---opt--alien-opt) and `--check-contracts`.
  - Native [`--verify-native`](verification-and-security.md#3-zero-dependency-native-certifying-verifier---verify-native--alien-verify) and kernel-checked [Lean 4 proofs](verification-and-security.md#2-mechanized-lean-4-extraction--alien---verify).

See the **[Language Guide](language-guide.md#execution--checking-tradeoff-continuum)** and **[CLI & Tooling](cli-and-tooling.md#execution--checking-tradeoff-continuum)** for the full tier breakdown, and **[Benchmarks](benchmarks.md)** for measured compile and run times.

---

## How Alien Compiles

```text
.aln source -> reader + hygienic macros -> typechecker, !T uniqueness, static caps
            -> AIR-H (typed SSA, facts, FBIP reuse, unboxed f64)
            -> AIR-L (GC/layout SSA, GVN, DCE) -> hole-aware linear-scan RA
            -> x86-64 (AVX2/SSE2/FMA), AArch64 (128-bit NEON), or WebAssembly (wasm32)
            -> static ELF64 · ELF64/Mach-O/COFF .o · .wasm/WASI · XAO7 · W^X JIT
```

One compiler (239 Stage-0 Alien modules under [`src/`](../src/): 219 core + 20 opt-in ACR) lowers user code and the runtime through a single pipeline with no external assembler, linker, or libc for default Linux ELF64 executables or `.o`/`.obj`/`.wasm` emission:

- **[10 supported targets](MULTI-TARGET.md#1-supported-targets--default-static-invariant) across 3 architectures**:
  - `x86-64-linux`, `aarch64-linux`, `aarch64-apple-darwin`, `aarch64-apple-ios`, `aarch64-apple-ios-sim`, `aarch64-linux-android`, `x86-64-linux-android`, `x86-64-pc-windows-msvc`, `wasm32-unknown-unknown`, and `wasm32-wasi`.
- **Portable runtime & ACR**: the runtime is written in Alien-S and lowers through the same pipeline; `--acr` swaps in the opt-in [ACR](ACR.md) green-actor runtime (epoll on Linux/Android, kqueue on Apple Silicon).
- **Further reading**: [Supported Targets table](MULTI-TARGET.md#1-supported-targets--default-static-invariant), [AIR spec](AIR.md), [Compiler Internals](internals.md), and [Benchmarks](benchmarks.md).

---

## Benchmarks & Visual Overview

Every chart below is generated automatically from live benchmark runs (`make bench`, `make verify`, and the 6-language concurrency harness). For the complete auto-updated tables, exact hardware details, and reproduction commands, see **[Full Benchmarks & Charts](benchmarks.md)**.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/lang-compile-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/lang-compile-light.svg"><img src="assets/bench/lang-compile-light.svg" alt="Compile Time (ms)" width="390"></picture>
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/lang-parse-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/lang-parse-light.svg"><img src="assets/bench/lang-parse-light.svg" alt="Runtime: parse-audit (ms)" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/lang-eval-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/lang-eval-light.svg"><img src="assets/bench/lang-eval-light.svg" alt="Runtime: eval-symbolic (ms)" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/lang-parallel-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/lang-parallel-light.svg"><img src="assets/bench/lang-parallel-light.svg" alt="Runtime: parallel-batch (ms)" width="390"></picture>
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/conc-1-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/conc-1-light.svg"><img src="assets/bench/conc-1-light.svg" alt="Actor Ping-Pong (ns/hop)" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/conc-2-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/conc-2-light.svg"><img src="assets/bench/conc-2-light.svg" alt="HTTP/1.1 Keep-Alive (req/s)" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/conc-3-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/conc-3-light.svg"><img src="assets/bench/conc-3-light.svg" alt="1,000-Actor Ring (ns/hop)" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/conc-4-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/conc-4-light.svg"><img src="assets/bench/conc-4-light.svg" alt="Actor Churn (us/actor)" width="390"></picture>
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/verif-1-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/verif-1-light.svg"><img src="assets/bench/verif-1-light.svg" alt="Formal Verifiability: Handwritten Lean 4 Proof LOC" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/verif-2-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/verif-2-light.svg"><img src="assets/bench/verif-2-light.svg" alt="Formal Verifiability: Manual Proof Hypotheses" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/verif-3-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/verif-3-light.svg"><img src="assets/bench/verif-3-light.svg" alt="Formal Verifiability: Static Verification Hazards" width="390"></picture>
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/tokens-1-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/tokens-1-light.svg"><img src="assets/bench/tokens-1-light.svg" alt="Agent Token Efficiency: Est. LLM Tokens" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/tokens-2-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/tokens-2-light.svg"><img src="assets/bench/tokens-2-light.svg" alt="Agent Token Efficiency: Non-Comment Code LOC" width="390"></picture>
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/code-1-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/code-1-light.svg"><img src="assets/bench/code-1-light.svg" alt="Source Size: Total LOC and Est. Tokens" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/bench/code-2-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/bench/code-2-light.svg"><img src="assets/bench/code-2-light.svg" alt="Compiled Binary / Bytecode Footprint" width="390"></picture>
</p>

---

## Formal Verification in Plain English

You do not need to know theorem provers, Lean, or formal-methods jargon to benefit from verification in Alien. Write ordinary pure Alien functions with short one-line contracts on inputs and outputs to prevent entire bug classes across **every possible input**, not just the cases a unit test happens to check:

- **Bug classes prevented**: use-after-free, data races, silent integer overflow, out-of-bounds indexing, SQL/HTML injection, and broken business invariants.
- **Fast local checks with zero dependencies (`--verify-native`)**: Alien's built-in verifier checks your contracts mathematically inside your normal edit-compile loop without installing Lean or Python.
- **Independent mathematical proof kernel (`--verify`)**:
  - Translates pure functions and contracts mechanically into Lean 4 and checks every step with Lean's small, independently audited proof kernel.
  - **`0 sorry`** means zero skipped steps and zero unproven assumptions: every branch and edge case was checked completely by the proof kernel.
- **Proven in practice, not just theory**: Alien's verifiers have already caught real shared-memory bank conflicts, uninitialized GC-root slots, unsafe IR optimizations, and KV-pager overflow bugs during active development.

Further reading:

- **[Why Formal Verification (and Why Lean 4)?](verification-and-security.md#why-formal-verification-and-why-lean-4)**: plain-English walkthrough.
- **[Empirical Proof: Real Bugs Caught by Verification](verification-and-security.md#empirical-proof-real-bugs-caught-by-verification)**: concrete in-tree regressions.

---

## Alien by Example

### 1. Generic ADTs, Exhaustive `match` & Verified Refinements

Define generic algebraic data types, guard patterns with `:when`, and attach inline refinement contracts.

Contracts are checked statically by the [native verifier](verification-and-security.md#3-zero-dependency-native-certifying-verifier---verify-native--alien-verify) or discharged automatically in [Lean 4](verification-and-security.md#2-mechanized-lean-4-extraction--alien---verify):

```lisp
(data (Option a)
  (None)
  (Some (val a)))

;; Extracts a positive payload, falling back to a non-negative default.
(def unwrap-positive ((opt (Option i64)) (fallback i64 (>= fallback 0))) -> (i64 (>= result 0))
  (match opt
    (None fallback)
    ((Some v) :when (> v 0) v)
    ((Some _) fallback)))

(def demo () -> (i64 (>= result 0))
  (+ (unwrap-positive (Some 42) 0)
     (unwrap-positive (None) 7)))
```

Compile, run, and verify it:

```bash
build/alien --file unwrap.aln --run demo
# => 49

# Zero-dependency native certifying verifier (no Lean or Python required)
build/alien --file unwrap.aln --verify-native --json
# => {"ok":true,"stage":"verify-native",...,"contracts":2,"specs":2,"vcs":18,"kernel_certs":12,...}

# Auto-extract to Lean 4 and prove every contract (zero skipped steps; requires lean4)
build/alien --file unwrap.aln --lean --out unwrap.lean
build/alien --file unwrap.aln --verify --json
```

[`--lean`](verification-and-security.md#2-mechanized-lean-4-extraction--alien---verify) automatically generates self-contained, zero-`partial`, zero-Mathlib Lean 4 definitions and auto-discharged contract theorems directly from unmodified pure Alien functions:

```lean
inductive OptionVal (a : Type) where
  | none : OptionVal a
  | some (val : a) : OptionVal a
  deriving Repr, DecidableEq

def unwrap_positive_typed (__xal_var_opt : OptionVal Int) (__xal_var_fallback : Int)
    (_h_req0 : __xal_var_fallback ≥ 0 := by ...) : Int :=
  match __xal_var_opt with
  | .none => __xal_var_fallback
  | .some __xal_var_v => if _h_wg : __xal_var_v > 0 then __xal_var_v else ...

theorem unwrap_positive_spec (__xal_var_opt : OptionVal Int) (__xal_var_fallback : Int)
    (_h_req0 : __xal_var_fallback ≥ 0) :
    let __xal_result := unwrap_positive_typed __xal_var_opt __xal_var_fallback _h_req0
    __xal_result ≥ 0 := by
  dsimp only [unwrap_positive_typed]; repeat (first | rfl | split | omega | ...)
#print axioms unwrap_positive_spec
```

**Why this beats unit tests alone (and goes beyond Rust):** Once you write a function with a contract, you get automatic mathematical guarantees against regressions across **every possible input**. That catches bad refactors that unit tests and borrow checkers miss, such as dropping the overdraft guard below:

```lisp
(def debit-safe ((balance i64 (>= balance 0)) (spend i64 (>= spend 0)))
    -> (i64 (and (>= result 0) (<= result balance)))
  (if (> spend balance) 0 (- balance spend)))  ; dropping the `if` fails --verify / --verify-native
```

If a refactor drops the guard, unit tests with `spend <= balance` still pass, but both `alien --verify-native` and `alien --verify` reject the changed implementation.

- **Extracted examples**: 13 auto-extracted theorems in [`bench/verify/contracts_demo.lean`](../bench/verify/contracts_demo.lean) and 8 compiler/evaluator theorems in [`bench/verify/alien_proofs.lean`](../bench/verify/alien_proofs.lean).
- **Further reading**: [Empirical Proof: Real Bugs Caught by Verification](verification-and-security.md#empirical-proof-real-bugs-caught-by-verification) and [Why Formal Verification & Workflows](verification-and-security.md#why-formal-verification-and-why-lean-4).

### 2. Parameterized Containers, Polymorphic Functions & Typed `Result`

Combine zero-cost [`(type ...)`](language-guide.md#type-aliases-type) aliases, statically unified containers like `(map str i64)` and `(pair a b)`, and explicit function-level type parameters `(def (swap a b) ...)`.

Pair them with pure [`Option`](../lib/result.aln#L19)/[`Result`](../lib/result.aln#L22) propagation using [`let-result`](../lib/macros.aln#L373):

```lisp
(import result)
(import macros)

(type Scores (map str i64))

(def (swap a b) ((p (pair a b))) -> (pair b a)
  (cons (cdr p) (car p)))

(def total-pair ((scores Scores) (k1 str) (k2 str)) -> (Result i64 str)
  (let-result ((a (option-to-result (map-get-opt scores k1) "missing k1"))
               (b (option-to-result (map-get-opt scores k2) "missing k2")))
    (Ok (+ a b))))

(def demo ()
  (let ((scores (put (put (make-map) "alice" 19) "bob" 23)))
    (list (swap (cons "ok" 42))
          (result-unwrap-or (total-pair scores "alice" "bob") -1)
          (result-unwrap-or (total-pair scores "alice" "carol") -1))))
```

```bash
build/alien --lib-dir lib --file scores.aln --caps none --run demo
# => ((42 . "ok") 42 -1)
```

If you are coming from TypeScript, the declarations above look like this with simplified names. Run `build/alien --lib-dir lib --file scores.aln --render ts` to see the full module and its generated names.

```ts
export type Scores = ReadonlyMap<string, bigint>;
export function swap<A, B>(p: [A, B]): [B, A] { ... }
export function totalPair(scores: Scores, k1: string, k2: string): Result<bigint, string> { ... }
```

Notice that `(def (swap a b) ((p (pair a b))) ...)` attaches the **type parameters** `<A, B>` to the function name and places the value parameters in the next list.

See [Reading Alien Types: TypeScript, Rust & Lean 4 Mental Translation](language-guide.md#reading-alien-types-typescript-rust--lean-4-mental-translation) for the full mapping (including Rust ownership for `!T` unique handles and Lean 4 for verified refinements).

Generic type parameters can also carry lightweight trait bounds (`trait` / `impl`), resolved statically by monomorphization with zero runtime overhead. A trait may require supertraits with `:super`, ship default methods its impls inherit, and be implemented for a whole type constructor at once.

See [Lightweight Traits](language-guide.md#lightweight-traits--constrained-generics-trait-impl) in the Language Guide:

```lisp
(trait (Ord a)
  (cmp ((x a) (y a)) -> i64)
  (eqv ((x a) (y a)) -> bool))
(impl (Ord i64)
  (def cmp ((x i64) (y i64)) -> i64 (if (fx< x y) -1 (if (fx> x y) 1 0)))
  (def eqv ((x i64) (y i64)) -> bool (fx= x y)))
(def (max-of (a Ord)) ((x a) (y a)) -> a
  (if (fx> (cmp x y) 0) x y))
```

### 3. Human-Readable Code Review (`--render`)

Agents write pure S-expressions; humans review familiar typed **Python**, **TypeScript**, **JavaScript**, **Rust**, **Go**, **Erlang**, **C++20**, **Swift**, or **Kotlin** (plus `compact` Alien) without maintaining a second source of truth.

`;;` docblocks are preserved automatically, and `--lang swift` / `--lang kotlin` (`kt`) are available on standalone `build/alien-render`. The same `unwrap.aln` above renders cleanly across paradigms:

**Rust (`build/alien --file unwrap.aln --render rust`):**

```rust
// [Alien pure view (rust) | 2 fns, 1 structs | 0 effectful]

#[derive(Debug, Clone, PartialEq)]
pub enum Option<A> {
    None,
    Some(A),
}

/// Extracts a positive payload, falling back to a non-negative default.
pub fn unwrap_positive(opt: Option<i64>, fallback: i64) -> i64 {
    debug_assert!((fallback >= 0));
    let result = {
        match opt {
            Option::None => {
                fallback
            }
            Option::Some(v) if (v > 0) => {
                v
            }
            Option::Some(_) => {
                fallback
            }
        }
    };
    debug_assert!((result >= 0));
    result
}
// ... (pub fn demo() -> i64 omitted for brevity)
```

**Go (`build/alien --file unwrap.aln --render go`):**

```go
// [Alien pure view (go) | 2 fns, 1 structs | 0 effectful]
package alien

type Option[A any] interface {
	isOption()
}

type None[A any] struct{}

func (None[A]) isOption() {}

type Some[A any] struct {
	Val A
}

func (Some[A]) isOption() {}

// Extracts a positive payload, falling back to a non-negative default.
func unwrapPositive(opt Option[int64], fallback int64) int64 {
	alAssert((fallback >= 0), "requires")
	result := func() int64 {
		__xar_m := opt
		if _, ok := __xar_m.(None[int64]); ok {
			return fallback
		}
		if __xar_v, ok := __xar_m.(Some[int64]); ok {
			v := __xar_v.Val
			_ = v
			if (v > 0) {
				return v
			}
		}
		if _, ok := __xar_m.(Some[int64]); ok {
			return fallback
		}
		panic("non-exhaustive")
	}()
	alAssert((result >= 0), "ensures")
	return result
}
// ... (semantics helpers & demo() omitted for brevity)
```

**Python (`build/alien --file unwrap.aln --render py`):**

```python
# [Alien pure view (python) | 2 fns, 1 structs | 0 effectful]
from __future__ import annotations
from dataclasses import dataclass
from typing import Generic, TypeVar
A = TypeVar("A")

@dataclass(frozen=True)
class None_(Generic[A]):
    pass

@dataclass(frozen=True)
class Some(Generic[A]):
    val: A

Option = None_[A] | Some[A]

# Extracts a positive payload, falling back to a non-negative default.
def unwrap_positive(opt: Option[int], fallback: int) -> int:
    assert (fallback >= 0), "requires"
    match opt:
        case None_():
            result = fallback
        case Some(v) if (v > 0):
            result = v
        case Some(_):
            result = fallback
    assert (result >= 0), "ensures"
    return result
# ... (demo() omitted for brevity)
```

Configure Git ([`--setup-git-diff`](cli-and-tooling.md#git-human-readable-diffs---setup-git-diff)) so `git diff` automatically renders `.aln` files in your preferred language:

```bash
build/alien --setup-git-diff py   # or js | ts | rust | go | erl
```

### 4. Pure by Default & Static Capability Checking

Functions with no capability annotation are pure. Any side effect must be declared and propagates transitively, so you can lock down a module with [`--caps`](verification-and-security.md#5-static-effect--capability-system-caps--dyn):

```lisp
;; Zero capability tags -> guaranteed pure
(def- double-all ((xs list)) -> list
  (if (null xs) nil (cons (* 2 (car xs)) (double-all (cdr xs)))))

;; Side effects require an explicit capability tag
(def main () !io
  (progn
    (print (double-all '(1 2 3 4)))
    'ok))
```

```bash
build/alien --file effects.aln --run main
# (2 4 6 8)
# ok

build/alien --file effects.aln --caps none --out-elf /tmp/effects
# => LispError: Capability error in main: declared !io not allowed by module --caps
```

**Why pure by default matters:**

1. **Deterministic testing & zero hidden-state bugs**: pure functions depend only on their arguments (and immutable constants), eliminating mutable global state, hidden mutation, and order-dependent state bugs.
2. **Fearless pure parallelism**: immutable values and statically checked pure workers (`par-let`, `pmap-vec`, `pfold`, all valid under `--caps none`) borrow read-only inputs across cores with no user-level locks, no defensive input copies, and no data races.
3. **Stronger compiler optimization**: purity lets the compiler safely apply GVN/CSE, DCE, bounds-check elimination (BCE), read-only PRE on non-loop joins, and in-place FBIP reuse ([compile & runtime benchmarks](benchmarks.md#3-runtime-comparison)).
4. **Static capability containment**: side effects (`!io`, `!fs-ro`, `!fs`, `!net`, `!exec`, `!actors`, `!jit`, `!try`, `!ffi`) are explicit and transitive, so AI-generated code or third-party modules can be locked down to `--caps none` at compile time.
5. **Direct formal verification**: pure functions in the modeled verification subset have no aliasing or mutation hazards, letting `alien --lean` / `--verify` extract them 1-to-1 into machine-checked proofs with zero skipped steps ([verifiability benchmarks](benchmarks.md#6-workload-5-lean-4-formal-verifiability)).

### 5. Pure Parallelism & Erlang-Style Actors

Because values are strictly immutable, fork-join parallelism ([`par-let`](api-reference.md#zero-capability-pure-concurrency), [`pmap-vec`](api-reference.md#zero-capability-pure-concurrency), deterministic [`pfold`](api-reference.md#zero-capability-pure-concurrency)) needs zero locks and even passes `--caps none`:

```lisp
(def- fib ((n i64) (a i64) (b i64)) -> i64
  (if (<= n 0) a (fib (- n 1) b (+ a b))))

(def main ()
  (par-let ((x (fib 35 0 1))
            (y (fib 36 0 1)))
    (let ((squares (pfold (lambda (n) (* n n)) + 0 '(1 2 3 4 5))))
      (list x y squares))))
```

```bash
build/alien --file parallel.aln --caps none --run main
# => (9227465 14930352 55)
```

For message-passing concurrency, spawn lean OS-thread actors with private heaps and selective [`recv-match`](api-reference.md#os-thread-actors--distributed-tcp-nodes):

- **Location transparency**: like Erlang, strict immutability unifies local multicore concurrency and distributed multi-node messaging under the exact same `send` / `recv-match` paradigm.
  - Multi-node primitives: [`node-listen`](api-reference.md#os-thread-actors--distributed-tcp-nodes), [`node-connect`](api-reference.md#os-thread-actors--distributed-tcp-nodes), [`make-pid`](api-reference.md#os-thread-actors--distributed-tcp-nodes).
- **Why this is unique**: languages like Go and Rust cannot provide this location-transparent model natively because of mutable shared memory and ownership constraints.

**Alien (`actors.aln`):**

```lisp
(data Msg
  (Result (id i64) (val i64)))

(def- worker ((parent pid) (id i64) (n i64)) !actors
  (send parent (Result id (* n n))))

(def main () !actors
  (let* ((me (self))
         (_w1 (spawn worker (list me 1 12)))
         (_w2 (spawn worker (list me 2 15))))
    (let ((a (recv-match ((Result _ v) v) ((:after 2000) 0)))
          (b (recv-match ((Result _ v) v) ((:after 2000) 0))))
      (+ a b))))
```

**Rendered Erlang (`build/alien --file actors.aln --render erl`):**

```erlang
% [Alien pure view (erlang) | 2 fns, 1 structs | 2 effectful]
% effects: spawn=2
-module(alien_mod).
-export([main/0]).

%% -type msg() :: {result, integer(), integer()}.

% local
% !caps: !actors
% -spec worker(pid(), integer(), integer()) -> any().
worker(Parent, Id, N) ->
    (Parent ! {result, Id, (N * N)}).

% !caps: !actors
main() ->
    Me = self(),
    _W1 = spawn(fun() -> worker(Me, 1, 12) end),
    _W2 = spawn(fun() -> worker(Me, 2, 15) end),
    A = receive
        {result, _, V} -> V
    after 2000 ->
        0
    end,
    B = receive
        {result, _, V_1} -> V_1
    after 2000 ->
        0
    end,
    (A + B).
```

```bash
build/alien --file actors.aln --run main
# => 369

# Or run the same actors on the opt-in ACR M:N preemptive green-actor runtime
build/alien --acr --file actors.aln --run main
# => 369
```

For massive concurrency (hundreds to 100k+ live actors), pass `--acr` (zero overhead on default stock builds):

- **Supervision & networking**: supervision trees ([`lib/acr_supervisor.aln`](../lib/acr_supervisor.aln)) and non-blocking TCP/UDP/Unix/DNS networking ([`lib/acr_net.aln`](../lib/acr_net.aln)).
  - Pure-Alien protocol & distributed libraries: HTTP/1.1/2/3, TLS 1.3, QUIC, WebSocket, gRPC, Raft, CRDTs, SWIM, OTP/ETS (see [ACR Reference](ACR.md)).
- **Guides & benchmarks**: see the **[Concurrency Guide](concurrency-guide.md)** for guidance on picking pure fork-join, stock OS threads, or ACR, and the [6-language concurrency benchmarks](benchmarks.md#4-concurrency-comparison---acr-6-languages).

> **Shorter with hygienic macros (token efficiency):** Alien compiles pure S-expressions with staged hygienic [`defmacro`](language-guide.md#staged-hygienic-macros-defmacro) (`var#` auto-gensyms prevent variable capture), collapsing recurring concurrency patterns into reusable one-liners with zero runtime overhead.
>
> A single 2-worker example does not save many tokens on its own, but `await-sum` scales to arbitrarily many workers or repetitive spawn/receive patterns across a codebase without repeating `spawn` or `recv-match`:
>
> ```lisp
> (defmacro await-sum (fn ms &rest jobs)
>   (if (null jobs)
>     0
>     `(progn
>        (spawn ,fn (list (self) ,@(car jobs)))
>        (+ (await-sum ,fn ,ms ,@(cdr jobs))
>           (recv-match ((Result _ v#) v#) ((:after ,ms) 0))))))
>
> (def main () !actors
>   (await-sum worker 2000 (1 12) (2 15)))  ; => 369 (scales to N workers)
> ```

Full runnable demos live under [`examples/`](../examples/):

- **Modules, [arenas](language-guide.md#scoped-pure-bump-arenas-with-arena) & SIMD**: [`hello_pure.aln`](../examples/hello_pure.aln)
- **Hygienic macros**: [`macros_demo.aln`](../examples/macros_demo.aln)
- **Zero-copy multicore actors**: [`multicore_actors.aln`](../examples/multicore_actors.aln) ([rendered Erlang](rendered/erlang/examples/multicore_actors.erl))
- **Authenticated TCP actors**: [`tcp_actors.aln`](../examples/tcp_actors.aln) ([rendered Erlang](rendered/erlang/examples/tcp_actors.erl))
- **Sandboxed remote JIT**: [`remote_jit_tcp.aln`](../examples/remote_jit_tcp.aln)

### 6. Fast Edit-Eval Loop & Hardened Sandboxes

Run untrusted code with bounded isolation, or keep a warm daemon running for sub-millisecond snippet evaluation:

- **Tier-1 in-process sandbox (`--sandbox`)**: W^X + fuel + memory caps ([details](verification-and-security.md#tier-1-hardened-in-process-sandbox-xa-jit-sandbox--xa-jit-sandbox-stats----sandbox)).
- **Tier-2 OS-isolated sandbox (`--safe-jit`)**: `seccomp-bpf` subprocess isolation ([details](verification-and-security.md#tier-2-os-isolated-subprocess-sandbox-xa-jit-sandbox-isolated----safe-jit)).
- **Warm `AF_UNIX` daemon**: [`--daemon-start`](cli-and-tooling.md#5-warm-af_unix-compile-daemon---daemon----fast---eval-fast) / [`--eval-fast`](cli-and-tooling.md#5-warm-af_unix-compile-daemon---daemon----fast---eval-fast) ([daemon docs](cli-and-tooling.md#5-warm-af_unix-compile-daemon---daemon----fast---eval-fast)).

```bash
# Tier-1 in-process W^X sandbox and Tier-2 fork + seccomp-bpf sandbox
build/alien --jit-aln sum.aln --sandbox --run main
build/alien --jit-aln sum.aln --safe-jit --run main

# Warm AF_UNIX daemon (--fast compiles and --eval-fast snippet RPC)
build/alien --daemon-start
build/alien --eval-fast '(def sq (x) (* x x))' --run sq --args '(9)' --json
build/alien --daemon-stop
```

---

## Quickstart

### Build & Test

On a machine with a prebuilt `build/alien-compiler` (or `BOOTSTRAP_BIN=/path/to/compiler`):

```bash
make all          # Build self-hosted alien-compiler (Stage-2 == Stage-3 fixed point) + all 16 native tools
make examples     # Compile & run the 6 core examples (Alien-ML and AlienTouch run separately)
make test         # Run all 24 test phases + tool self-tests (zero Python)
make test-acr     # Run the strict x86-64 ACR suite, including WebSockets and distributed actors
make test-acr-a64 # Run the AArch64 ACR suite under QEMU
make check        # Full gate: test + examples + verify (Lean 4 proofs)
```

On a brand-new host with **no prebuilt compiler binary** (Linux x86-64 or macOS Apple Silicon), run the one-time cold bootstrap first:

```bash
make bootstrap    # Stage-0 C VM -> Stage-1 -> Stage-2 == Stage-3 fixed point, then builds tools
make test
```

*What "Stage-2 == Stage-3 fixed point" means:*
- *Stage 1 is compiled from Alien source by the one-time C Stage-0 VM.*
- *Stage 2 is compiled by Stage 1, and Stage 3 is compiled by Stage 2.*
- *Stage 2 and Stage 3 are byte-identical, proving deterministic, self-consistent self-hosting.*

The Stage-0 step interprets the whole compiler in a small C VM, so it is the slowest part of the bootstrap and can run for a long time with no other output. It prints a progress line with elapsed time and resident memory every 30 seconds:

- **Progress interval:** set `ALIEN_HEARTBEAT_SECS` (for example `make bootstrap ALIEN_HEARTBEAT_SECS=10`), or `0` to turn the progress lines off.
- **Still working:** the elapsed time keeps rising and the memory figure changes between lines. Leave it running.

### Everyday Commands

```bash
# Instant JIT dev loop (optional --no-typecheck defers offline static typechecking)
build/alien --jit-aln app.aln --no-typecheck --run main

# Strict static typing (rejects unannotated user defs, explicit any, and bare containers)
build/alien --file app.aln --strict-types --run main

# Fast -O1 compile & run, or release -O2 binary (static ELF64, 0 libc)
build/alien --file examples/hello_pure.aln --opt --opt-stats --run demo
build/alien --file bench/mini_alien.aln -O2 --out-elf build/mini_alien_o2

# Format, render for code review, verify, or run Alien-native dev tools
build/alien --file app.aln --fmt-in-place
build/alien --file examples/hello_pure.aln --render py --annotate   # py|js|ts|rust|go|erl|cpp|compact
build/alien-render --lang swift examples/touch/counter.aln         # standalone also supports swift & kotlin/kt
build/alien --file app.aln --verify-native --json
build/alien --file app.aln --verify --opt --json
build/alien-run --lib-dir lib tools/scripts/alien-lsp.aln --help
build/alien-run --lib-dir lib tools/scripts/alien-flamegraph.aln --help
build/alien-run --lib-dir lib tools/scripts/alien-prop.aln --help

# Multi-file incremental build (.xao2 cache, 4 workers)
build/alien-link --manifest app.manifest --out-elf build/app \
  --compiler build/alien-compiler --cache-dir .xao_cache --workers 4

# Cross-compile with zero external assembler (10 targets across ELF64, Mach-O, COFF, WebAssembly)
build/alien --target aarch64-linux --file app.aln --out-elf build/app_arm64
build/alien --target aarch64-apple-darwin --lib --file lib_app.aln --out-obj build/app_macos.o --emit-header build/app.h
build/alien --target aarch64-linux-android --lib --file lib_app.aln --out-obj build/app_android.o
build/alien --target x86-64-pc-windows-msvc --lib --file lib_app.aln --out-obj build/app_win64.obj
build/alien --target wasm32-wasi --file app.aln --out-obj build/app.wasm

# Run the loopback TCP echo example from docs/concurrency-guide.md (save as tcp_echo.aln)
build/alien --acr -O2 --lib-dir lib --acr-workers 4 --file tcp_echo.aln --run main
# => "hello-acr"
```

> **Dependencies**:
> - **Zero external toolchain**: Default static Linux ELF64 binaries, relocatable `.o`/`.obj`/`.wasm` emission, and the compiler itself need only the OS kernel (zero `gcc`/`as`/`ld`/`libc`/Python); the day-to-day toolchain also assumes a POSIX shell and standard coreutils/findutils.
> - **Optional external tools**: Needed only for the one-time cold `make bootstrap` (C11 compiler + `libm`), `make verify` (`lean` only, zero `python3`), and optional host linking (`--link-*`, macOS `clang`, Android NDK, or Win64 `lld-link`/`link.exe`).
> - **Preflight**: Run [`./tools/scripts/setup-deps.sh`](../tools/scripts/setup-deps.sh) `--check` to inspect optional cross-check tools (`as`/`ld`, `objdump`, `node`, `gcc`, `rustc`, `lean`, `qemu-aarch64`).
> - **Full matrix**: See [CLI & Tooling: Dependencies](cli-and-tooling.md#2-dependencies--optional-tools) and [Multi-Target Guide](MULTI-TARGET.md).

---

## Where to Go Next

- **[Language Guide](language-guide.md)**: Full syntax, type system, ADTs, traits, macros, affine `!T`, arenas, 3-layer error handling, and [Coding Best Practices](language-guide.md#coding-best-practices).
- **[API & Builtins Reference](api-reference.md)**: Complete reference for builtins, collections, SIMD vectors, syscalls, `lib/macros.aln`, `lib/result.aln`, and `lib/`.
- **[CLI & Tooling](cli-and-tooling.md)**: Every `alien` flag, warm compile daemon, incremental `.xao` builds, `--render`, LSP, flamegraph profiler, and property tester.
- **[Concurrency Guide](concurrency-guide.md)** & **[ACR Runtime Reference](ACR.md)**: Fork-join parallelism, stock OS-thread actors, and `--acr` M:N green actors.
- **[Multi-Target & C-ABI Guide](MULTI-TARGET.md)**: All 10 targets, C-ABI FFI, Apple XCFramework and Android AAR embedding.
- **[Verification & Security](verification-and-security.md)**: Plain-English guide to verification, Lean 4 extraction, `--verify-native`, `--opt`, capabilities, and W^X + `seccomp-bpf` sandboxes.
- **[Benchmarks & Charts](benchmarks.md)**: Auto-updated 7-language, 6-language concurrency, Alien-ML, and Lean 4 tables.
- **[Documentation Index](README.md)**: Full map of the Alien Stack (Language, AlienDB, AlienWeb, AlienTouch, Alien-ML, AlienDW).
