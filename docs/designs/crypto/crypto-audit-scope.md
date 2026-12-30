# Alien Cryptography: External Audit Scope & Readiness Package

**Version 3.1** (every count below reflects `VERIFY_CRYPTO_STRICT=1 make verify-crypto` and `./bench/crypto/run.aln <dir> 91 11` on the current tree).

This document is the self-contained scoping package for an **independent third-party cryptographic audit** of Alien's built-in cryptography. It lists every primitive in scope, where its code lives and how large it is, which capability boundary it runs under, its constant-time (CT) status and machine-checked CT-taint coverage, which Lean 4 theorems exist for it (separating proofs about **directly extracted** source from proofs about **hand-written reference models**), which differential and adversarial tests run against it, and what is explicitly out of scope. It ends with a threat model, single-command reproduction instructions, a prioritized checklist for auditors and the results of an internal red-team pass over that checklist.

> **Status:** Alien's cryptography has **not** undergone an independent external third-party audit. Everything below is internal assurance (formal proofs, differential testing, CT-taint analysis, machine-code leaf audit, statistical timing tests, hostile-input CVE fuzzing, static footgun linting and an internal mock audit; see [Section 10](#10-internal-red-team-pass-v30)). The internal pass is not a substitute for an external audit. Alien is not FIPS 140-3 or Common Criteria validated.
>
> **Related docs:** [Security & Cryptography Showcase](../../security-showcase.md) · [Cryptography Architecture & Disclaimers](../../cryptography.md) · [Verification & Security](../../verification-and-security.md) · [Crypto Benchmarks](../../../bench/crypto/README.md) · [`tests/crypto/README.md`](../../../tests/crypto/README.md)

## Table of Contents

1. [Audit Target & Ground Rules](#1-audit-target--ground-rules)
2. [Assurance Evidence at a Glance](#2-assurance-evidence-at-a-glance)
3. [Primitive Inventory](#3-primitive-inventory)
4. [Lean 4 Proof Inventory: Extraction vs Reference Model](#4-lean-4-proof-inventory-extraction-vs-reference-model)
5. [Constant-Time Evidence & Its Limits](#5-constant-time-evidence--its-limits)
6. [Reproducible Verification](#6-reproducible-verification)
7. [Threat Model](#7-threat-model)
8. [Out of Scope & Known Boundaries](#8-out-of-scope--known-boundaries)
9. [Priority Audit Focus Checklist](#9-priority-audit-focus-checklist)
10. [Internal Red-Team Pass (v3.0)](#10-internal-red-team-pass-v30)

---

## 1. Audit Target & Ground Rules

- **Pin a commit.** Record `git rev-parse HEAD` at kickoff; every count in this document was measured on the revision that added it and must be re-measured on the pinned commit with the commands in [Section 6](#6-reproducible-verification).
- **Language and toolchain.** All primitives are written in Alien (an S-expression language) and compiled by Alien's own self-hosted compiler to static x86-64 and AArch64 ELF binaries with no libc, OpenSSL or C code. Hardware AEAD and SHA leaves are machine code emitted by the compiler's own encoders (no external assembler). The compiler is therefore part of the trusted computing base (TCB); its Stage-2 == Stage-3 byte-for-byte fixed point is checked by `make`.
- **Two tiers of code.**
  - *Pure library modules* under [`lib/`](../../../lib/) compile under `--caps none --strict-types`: the compiler statically rejects any filesystem, network, process or FFI effect in them.
  - *Runtime builtins* under [`src/`](../../../src/) (AES-GCM, ChaCha20-Poly1305, SHA-256, Keccak, `i64-vec-ntt`, CSPRNG, zeroization) are written in Alien-S (a typed runtime dialect lowered through the same AIR pipeline), plus hand-emitted ISA-specific leaves.
- **Protocol layer.** TLS 1.3 and QUIC live in [`lib/acr_tls_mods/acr_tls*.aln`](../../../lib/acr_tls_mods/acr_tls.aln) and [`lib/acr_tls_mods/acr_quic*.aln`](../../../lib/acr_tls_mods/acr_quic.aln) and run under the opt-in ACR actor runtime (`--acr`), with `!io`, `!fs-ro` and `!actors` capabilities (sockets go through the `--acr` runtime's `!io` builtins).

## 2. Assurance Evidence at a Glance

Runtime evidence below comes from a baseline `VERIFY_CRYPTO_STRICT=1 make verify-crypto` run on x86-64 with Lean 4.36.0, OpenSSL 3.5.9 and `qemu-aarch64`. The current proof inventory is in [Section 4](#4-lean-4-proof-inventory-extraction-vs-reference-model).

- **Lean 4.36.0 proof gate:**
  - **Measured value:** `AlienPrelude.lean` (107) + `AlienTypedPrelude.lean` (339) + **34** crypto files (**36** files / **1,732** public theorems total, including **1,286** crypto public / **1,808** total: 603 extraction proofs across 15 files + 597 reference-model proofs across 5 files imported by extracted proofs + 86 generated `AlienNative` typed-to-`AVal` bridge theorems across 11 of the 12 `--typed` extracted modules, incl. `Asn1DerExtractedProof.lean` with 9 general-decoder DER INTEGER/BIT STRING/bounds proofs + live canonical uniqueness `asn1_integer_ok_p_canonical_unique`, `QuicKeyUpdateExtractedProof.lean` with 4 RFC 9001 s6.2 `sku-can-initiate-phase-ok` proofs, `SlhDsaExtractedProof.lean` with 11 FIPS 205 extracted proofs 100% live-mutant-bound, `MlDsaNttExtractedProof.lean` with 92 proofs incl. live-extracted canonical FIPS 204 hint decoding, `NoiseExtractedProof.lean` with 28 Noise rev 34 proofs, `TlsSansIoExtractedProof.lean` with 32 TLS/QUIC sans-I/O proofs, `P256ExtractedProof.lean` with 70 incl. SafeGCD `divsteps_26_invariants` and the square root check, `TlsQuicKeyScheduleExtractedProof.lean` with 33, and `TlsQuicHelpersExtractedProof.lean` with 13; **0** uncoupled crypto debt files); 0 `sorry` / `axiom` / `opaque` / `native_decide` / `macro`, `-DwarningAsError=true`, all public theorems axiom-audited
  - **Source:** [Section 4](#4-lean-4-proof-inventory-extraction-vs-reference-model), [`bench/verify/run_verify.aln`](../../../bench/verify/run_verify.aln)
- **Extraction drift checks:**
  - **Measured value:** `AlienPrelude` + `AlienTypedPrelude` + all **14** bridges re-extracted on every gate run; **11/11** live drift checks; **10/10** negative checks (hand-edited Field25519, ML-DSA, P-256, ChaCha20/GHASH, TLS/QUIC key-schedule, TLS/QUIC sans-I/O, Noise rev 34, SLH-DSA, ASN.1 DER, and QUIC Key Update bridges must be rejected)
  - **Source:** `check-mldsa-extraction.aln`, `check-p256-extraction.aln`, `check-crypto-extraction.aln`, `check-aes-poly-extraction.aln`, `check-chacha-ghash-extraction.aln`, `check-tls-quic-extraction.aln`, `check-tls-sansio-extraction.aln`, `check-noise-extraction.aln`, `check-slhdsa-extraction.aln`, `check-asn1-der-extraction.aln`, `check-quic-ku-extraction.aln`
- **OpenSSL 3.5.9 / reference-oracle differential checks:**
  - **Measured value:** **89,245+** including standalone `--full` SLH-DSA (**89,105+** in default `verify-crypto`), 0 mismatches (41,484 classical + runtime AEAD; 42,608 SHA-3 / ML-KEM-512/768/1024 / hybrids; 1,080 ML-DSA; **204/204** FIPS 205 SLH-DSA across 7 parameter sets in default `verify-crypto` and **344/344** across all 12 sets with standalone `diff_slhdsa_openssl.aln --full`; **864 Post-Quantum Hybrid Noise** implementation-parity checks across all 36 Alien-defined hybrid suites incl. bidirectional rekey via `diff_noise_pq_openssl.aln`; **720 CT AES-256-CBC/PKCS#7 & streaming SHA-256/HMAC/CBC** checks across HW + SW modes via `diff_crypto_stream_openssl.aln`; **724 Signal XEdDSA (XEd25519) & BLAKE3** checks via `diff_crypto_xeddsa_blake3.aln`; 96 JWKS/JWS; 485 RFC 9180 HPKE / X-Wing; 840 RFC 8452 AES-256-GCM-SIV)
  - **Source:** [`tests/crypto/openssl_diff/diff_*.aln`](../../../tests/crypto/openssl_diff/)
- **HW AEAD v2 OpenSSL sweep:**
  - **Measured value:** 1,289 lengths in `0..16384`, 7 sweeps (8,062 digest-line comparisons: six full 1,289-length sweeps and one 328-length quick sweep) across hardware, `ALIEN_NO_HW_AEAD=2` (4-block AES-NI), `ALIEN_NO_HW_AEAD=3` (8-block ymm VAES), `ALIEN_NO_HW_AEAD=1`, and AArch64, plus 5 AES block-mode builtins, dead-stack scrub probe, and the Windows x64 / Apple arm64 leaf-linkage audit; 25/25 checks
  - **Source:** [`tests/crypto/hw_aead_v2_driver.aln`](../../../tests/crypto/hw_aead_v2_driver.aln)
- **Live protocol interop & `SecretSlot` zero-residue:**
  - **Measured value:** ML-DSA-44/65/87 X.509 with OpenSSL, TLS 1.3 and QUIC `X25519MLKEM768` with OpenSSL `s_server` / `s_client` on x86-64 and AArch64, **7/7** live OpenSSL 3.5.9 `libssl` memory-BIO TLS 1.3 sans-I/O interop cases (1-RTT, HRR+cookie, PQ hybrid, mTLS Ed25519); live `/proc/self/mem` zero-residue verification for non-moving `SecretSlot` key slabs (`tests/crypto/secret_slot_residue_test.aln`)
  - **Source:** `pqc_x509_ssh_test.aln`, `tls_sansio_openssl_test.aln`, `t63_acr_tls_aes256_mldsa_pq.aln`, `t64_acr_quic_pq_hw_aead.aln`, [`tests/crypto/secret_slot_residue_test.aln`](../../../tests/crypto/secret_slot_residue_test.aln)
- **CT-taint verifier:**
  - **Measured value:** **4,232** checks in `ct_taint_test.aln`, a suite total that also counts hand-written dumps and command-line checks (AIR-L Level A + post-RA MIR Level B on **x86-64 and AArch64** at `-O1` and `-O2`, field-sensitive struct taint, cross-label GPR and stack-slot equality tracking, variable-shift taint, end-to-end `lib/secret_mods/crypto_xeddsa.aln` `xeddsa-sign` [secret key/msg/nonce] and `lib/secret_mods/crypto_blake3.aln` `blake3-keyed` / `blake3-keyed-xof` [48 B + 131 B] / `blake3-derive-key` [32 B + 48 B + 131 B] / `blake3-keyed-verify`, extracted `lib/secret_mods/crypto_stream.aln` `pkcs7-scan-ct`/`pkcs7-pad-len-ct`/`ct-slice`/`ct-cat-slice`, `bytes-sha256-compress`, `bytes-aes256-cbc-{encrypt,decrypt}`, Noise rev 34 AESGCM & chained DH+ML-KEM SHA-256 HKDF+AESGCM composition probes, QUIC sans-I/O, SHA-512/SHA-384, `secret-slot-aead-{seal,open}-into`/`secret-slot-quic-1rtt-{seal,open}-into`/`bytes-aes256-gcm-siv`/`bytes-modexp-ct`/`bytes-chacha20-{block,xor}`/`bytes-aes128-ccm-star-{seal,open}`/keyed HMAC summaries, and all 40 borrowed-buffer `rt_zc_*`/`rt_w1d_aead_tag_eq`/`rt_zc_zero_bytes` runtime kernels plus `rt_ffi_zc_*` wrappers via `--ct-rt`, **zero pinned findings**) + **20** SLH-DSA CT-taint checks (`slhdsa_ct_taint_test.aln`) + **57** user-facing diagnostic & `;; ct-check:` docblock checks + **53** `crypto_safe` static misuse/CT checks
  - **Source:** [`tests/crypto/constant_time/ct_taint_test.aln`](../../../tests/crypto/constant_time/ct_taint_test.aln), [`tests/crypto/constant_time/slhdsa_ct_taint_test.aln`](../../../tests/crypto/constant_time/slhdsa_ct_taint_test.aln), [`user_ct_ergonomics_test.aln`](../../../tests/crypto/constant_time/user_ct_ergonomics_test.aln), [`crypto_safe_static_test.aln`](../../../tests/crypto/crypto_safe_static_test.aln)
- **Machine-code CT leaf audit:**
  - **Measured value:** **1,010** suite checks in `ct_leaf_audit_test.aln` (**671** real ELF/object/negative checks + **1** JIT ECC fuel check covering all x86-64 VAES [incl. 16-block `rt_aead_aes256_cbc_hw`], AVX-512 IFMA/VL ModExp/ChaCha20/Keccak/SHA-512/GCM-SIV, AVX2, BMI2/ADX ECC/ModExp, SHA-NI and AArch64 AESE / 4-block AESD/AESIMC / PMULL, NEON, SHA-1/SHA-2/SHA-3 leaves plus all C-ABI zero-copy shims `alien_*`, `xa_lf_fast_alien_*`, `xa_lf_slow_alien_*` and AArch64 outlined/TC trampoline helpers across `--lib-tc=gs`, `--lib-tc=r15`, and `aarch64-linux`, plus **338** synthetic `--ct-leaf-hex` regression checks); **123/123** leaf-audit unit tests run in the separate `alien-ir-verify --selftest` gate
  - **Source:** [`tests/crypto/constant_time/ct_leaf_audit_test.aln`](../../../tests/crypto/constant_time/ct_leaf_audit_test.aln), `alien-ir-verify --ct-leaf`
- **Hostile-input CVE fuzzer & repo footgun audit:**
  - **Measured value:** **444** CVE-class parser/verifier checks + **3,600** deterministic fuzz mutations (1,600 asserted + 2,000 crash-only) across `-O1`/`-O2`/GC64K; repo-wide static crypto footgun linter (**18** rules, **301** v2 self-test cases) + **39** pure `--caps none --strict-types` crypto modules + Web Live import-size budget (`62,920 <= 819,200 B`), plus `zc_runtime_test.aln` dead-stripping check (zero `rt_zc_*` / `rt_aead_*` symbols in x86-64 and AArch64 hello-world ELFs)
  - **Source:** [`adversarial_cve_suite.aln`](../../../tests/crypto/adversarial_cve_suite.aln), [`crypto_footgun_audit.aln`](../../../tests/crypto/crypto_footgun_audit.aln)
- **Statistical timing:**
  - **Measured value:** `dudect` Welch t-test harnesses (7 CT rows + gated non-CT positive control; 7 linked native experiments + early-exit control)
  - **Source:** [`ct_dudect_harness.aln`](../../../tests/crypto/constant_time/ct_dudect_harness.aln), [`ct_dudect_linked.aln`](../../../tests/crypto/constant_time/ct_dudect_linked.aln)
- **Adversarial vectors:**
  - **Measured value:** **946** Wycheproof-derived assertions over every classical primitive (AES-128/256-GCM, ChaCha20-Poly1305, X25519, Ed25519, ECDSA P-256, RSA PKCS#1 v1.5 / PSS, HMAC, HKDF, PBKDF2) and **340** ACVP-style FIPS 203 / 204 known-answer and edge assertions (ML-KEM-512/768/1024, ML-DSA-44/65/87), every expected value pinned against OpenSSL 3.5.9, at `-O1`/`-O2`/GC64K and AArch64 (all 946 + 340 pass); plus the earlier curated set. Vectors are generated locally in the upstream Wycheproof and ACVP test-group taxonomy (**not** an import of the upstream JSON files and **not** an ACVP certificate)
  - **Source:** [`wycheproof_corpus_test.aln`](../../../tests/crypto/wycheproof_corpus_test.aln), [`acvp_pqc_kat_test.aln`](../../../tests/crypto/pqc/acvp_pqc_kat_test.aln), [`wycheproof_acvp_test.aln`](../../../tests/crypto/wycheproof_acvp_test.aln)

## 3. Primitive Inventory

Line counts are physical lines (`wc -l`), refreshed for v2.0. "CT-taint" means the named functions pass `alien-ir-verify --ct-check` at both levels on both targets; "not audited" means no function of that primitive is checked by the verifier today (its CT status rests on construction, review and `dudect` sampling). OpenSSL, Wycheproof-style and `dudect` columns refer to the drivers in [Section 2](#2-assurance-evidence-at-a-glance).

- **SHA-256, HMAC-SHA256:**
  - **Standard:** FIPS 180-4, RFC 2104/4231
  - **Code (lines):** Builtin in [`src/air/rt/xa_air_rt_w1_data_str.aln`](../../../src/air/rt/xa_air_rt_w1_data_str.aln) (2,032), SHA-NI leaf in [`src/xa_comp_mod_tramp.aln`](../../../src/xa_comp_mod_tramp.aln) (2,566), [`lib/crypto.aln`](../../../lib/crypto.aln) (1,467), [`lib/crypto_hash.aln`](../../../lib/crypto_hash.aln) (47)
  - **Capability:** Pure builtin / `--caps none`
  - **Constant-time status / CT-taint:** Data-independent compression; the hand-emitted `rt_sha256_blocks_shani` leaf (x86-64 SHA-NI, AArch64 SHA-2) is audited by `--ct-leaf`; the portable compressor is not CT-taint audited
  - **Lean 4:** None
  - **Tests:** OpenSSL diff (`sha256`, `hmac_sha256`), HW/scalar parity at 518 lengths on both targets
  - **Known boundaries:** Tag compare must use `ct-eq` / `bytes-ct-eq`
- **SHA-512 / HMAC-SHA512 / HKDF / PBKDF2 / keyed HMAC / BLAKE2b / SHA-1 / CT ModExp:**
  - **Standard:** FIPS 180-4, RFC 2104/4231/5869/8018, RFC 7693, FIPS 180-4 SHA-1 (legacy)
  - **Code (lines):** `bytes-sha512` / `bytes-sha384` (`src/air/rt/xa_air_rt_w1_data_aead.aln`, AVX-512VL 4-word leaf `rt_sha512_blocks_avx512` in [`src/comp/xa_comp_aead_simd_x64.aln`](../../../src/comp/xa_comp_aead_simd_x64.aln)), `bytes-blake2b` ([`src/air/rt/xa_air_rt_w1_data_blake2b.aln`](../../../src/air/rt/xa_air_rt_w1_data_blake2b.aln)), `bytes-sha1`/`bytes-hmac-sha1` ([`src/air/rt/xa_air_rt_w1_data_sha1.aln`](../../../src/air/rt/xa_air_rt_w1_data_sha1.aln)), reusable keyed `bytes-hmac-sha256-{init,mac}` ([`src/air/rt/xa_air_rt_w1_data_hmac.aln`](../../../src/air/rt/xa_air_rt_w1_data_hmac.aln)), `bytes-modexp-ct` / `bytes-modexp-ct-x2` ([`src/air/rt/xa_air_rt_w1_data_modexp.aln`](../../../src/air/rt/xa_air_rt_w1_data_modexp.aln), [`src/comp/xa_comp_modexp_x64.aln`](../../../src/comp/xa_comp_modexp_x64.aln)), [`lib/crypto.aln`](../../../lib/crypto.aln), [`lib/acr_tls_mods/acr_tls_crypto.aln`](../../../lib/acr_tls_mods/acr_tls_crypto.aln)
  - **Capability:** `--caps none` / pure builtin
  - **Constant-time status / CT-taint:** Data-independent; AVX-512VL/BMI2 SHA-512, SHA-1 HW (x86-64 SHA-NI + AArch64 ARMv8 SHA-1), and AVX-512 IFMA52 + BMI2+ADX+AVX2 `bytes-modexp-ct` / `bytes-modexp-ct-x2` leaves audited by `--ct-leaf`; CT summaries modeled in `ct_taint_test.aln`
  - **Lean 4:** None
  - **Tests:** OpenSSL diff (`sha512`, `hmac_sha512`, `hkdf_sha256`, `pbkdf2_sha256`), Wycheproof corpus, SHA-512/384 HW/portable parity over 4,101 lengths on both targets
  - **Known boundaries:** SHA-1/HMAC-SHA1 are legacy/compatibility only (RFC 9155)
- **SHA-3 / SHAKE:**
  - **Standard:** FIPS 202
  - **Code (lines):** Keccak builtins in [`src/air/rt/xa_air_rt_w1_data_aead.aln`](../../../src/air/rt/xa_air_rt_w1_data_aead.aln) (1,861), [`lib/crypto_sha3.aln`](../../../lib/crypto_sha3.aln) (146)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Branch-free builtins with a CT summary (public pointer, lengths, rate, domain byte); SHA3-256/512 and SHAKE128 callers pass CT-taint
  - **Lean 4:** None
  - **Tests:** 42,608-check SHA-3 / ML-KEM / hybrids differential driver (42,074 SHA-3/SHAKE checks incl. every rate boundary)
  - **Known boundaries:** Builtin bodies are trusted through the summary
- **ChaCha20, Poly1305, ChaCha20-Poly1305:**
  - **Standard:** RFC 8439
  - **Code (lines):** [`lib/crypto.aln`](../../../lib/crypto.aln), AVX2 leaf in [`src/xa_comp_aead_x64.aln`](../../../src/xa_comp_aead_x64.aln), 16-block ZMM ChaCha20 + 8-way ZMM Poly1305 leaf `rt_aead_chacha20_avx512` in [`src/comp/xa_comp_aead_simd_x64.aln`](../../../src/comp/xa_comp_aead_simd_x64.aln), portable runtime in [`src/air/rt/xa_air_rt_w1_data_aead.aln`](../../../src/air/rt/xa_air_rt_w1_data_aead.aln), [`lib/acr_tls_mods/acr_quic_crypto.aln`](../../../lib/acr_tls_mods/acr_quic_crypto.aln)
  - **Capability:** `--caps none` / pure builtin
  - **Constant-time status / CT-taint:** ARX and masked Poly1305 final subtraction; fused AVX-512 / AVX2 / NEON opens authenticate while decrypting into a private buffer and wipe on mismatch. Portable opens verify before decrypting. Pure Alien: the quarter round, the full ChaCha20 block, the Poly1305 clamp, limb update, full-block loop, freeze and finish pass CT-taint on both targets; hand-emitted AVX-512 / AVX2 / NEON leaves audited by `--ct-leaf`
  - **Lean 4:** `ChaChaGhashAesProofs` (model), `ChaChaGhashExtractedProof` (extracted quarter round), `Poly1305Proofs` (model), `Poly1305ExtractedProof` (extraction)
  - **Tests:** OpenSSL diff (`chacha20_xor`, `poly1305`, seal/open, runtime AEAD incl. forced portable and AArch64, 7 AVX2 leaf cases), Wycheproof corpus (15/16/17-byte padding, every tag byte), `dudect` rows
  - **Known boundaries:** Hardware leaves sit outside MIR (machine-code audit by `--ct-leaf`)
- **AES-128/256 bitsliced:**
  - **Standard:** FIPS 197, SP 800-38A
  - **Code (lines):** [`lib/crypto_aes_ct.aln`](../../../lib/crypto_aes_ct.aln) (335)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Table-free Boyar-Peralta S-box; S-box circuit and linear layers pass CT-taint; full AES-128 / AES-256 block encryption (rounds, multi-value plane returns) and key schedule pass CT-taint on both targets
  - **Lean 4:** `AesCtExtractedProof` (extraction, 67) + `ChaChaGhashAesProofs`
  - **Tests:** 638 checks at `-O1`/`-O2`/GC64K, OpenSSL diff (`aes_ct_ecb`, `aes_ct_ctr`)
  - **Known boundaries:** Used by the exported AES-GCM functions of `crypto_hpke.aln`, by `crypto_safe.aln`, by QUIC header protection with AES-256 and by the Wi-Fi port. HPKE contexts run AES-GCM on the runtime builtins
- **AES-128/256-GCM (runtime):**
  - **Standard:** FIPS 197, SP 800-38D
  - **Code (lines):** [`src/air/rt/xa_air_rt_w1_data_aead.aln`](../../../src/air/rt/xa_air_rt_w1_data_aead.aln), [`src/xa_comp_aead_x64.aln`](../../../src/xa_comp_aead_x64.aln), [`src/comp/xa_comp_aead_a64.aln`](../../../src/comp/xa_comp_aead_a64.aln)
  - **Capability:** Pure builtin
  - **Constant-time status / CT-taint:** VAES + VPCLMULQDQ or AES-NI + PCLMULQDQ (x86-64), 4-block AESE/AESMC + Karatsuba PMULL/PMULL2 with stitched seal rounds (AArch64 Linux, `AT_HWCAP`-gated); arithmetic S-box + masked GHASH fallback (`ALIEN_NO_HW_AEAD=1`). Hand-emitted GCM leaves audited by `--ct-leaf` (at most 1 verdict branch per open; both AArch64 leaves and the x86-64 `_fast_` leaves are pinned by SHA-256); the portable runtime fallback is not CT-taint audited
  - **Lean 4:** `ChaChaGhashAesProofs` (model, GHASH and GCM algebra), `ChaChaGhashExtractedProof` (extracted software GHASH multiplication and reduction)
  - **Tests:** Runtime AEAD OpenSSL diff (2,217 cases x 6 modes), arbitrary-IV OpenSSL diff (`diff_aes_gcm_any_iv_openssl.aln`: 1,152 cells x 8 modes + `inc_32` wraparound), HW AEAD v2 sweep, NIST SP 800-38D cases 1-6 / 13-18, QEMU op-log evidence, Wycheproof corpus (runtime and pure paths: tag / AAD / ciphertext mutations, inc32 wrap)
  - **Known boundaries:** Default `bytes-aes*-gcm-{seal,open}` and high-level `crypto` APIs accept only 96-bit IVs (non-96-bit IVs fail closed); explicit `bytes-aes*-gcm-{seal,open}-iv` builtins support SP 800-38D Section 7.1 arbitrary-length IVs (`1..2^28` B); feature-detection and dispatch are in scope
- **AES-256-GCM-SIV, nonce-unique AEAD streams, typed keys:**
  - **Standard:** RFC 8452, RFC 8439, SP 800-38D, RFC 5869
  - **Code (lines):** [`src/air/rt/xa_air_rt_w1_data_siv.aln`](../../../src/air/rt/xa_air_rt_w1_data_siv.aln) (670), 16-block ZMM VAES + VPCLMULQDQ Montgomery POLYVAL leaf `rt_aead_aes256_gcm_siv_hw` in [`src/comp/xa_comp_aead_simd_x64.aln`](../../../src/comp/xa_comp_aead_simd_x64.aln) (866), [`lib/crypto_safe.aln`](../../../lib/crypto_safe.aln)
  - **Capability:** `--caps none` / pure builtin
  - **Constant-time status / CT-taint:** Hardware ZMM VAES+VPCLMULQDQ leaf audited by `--ct-leaf`; runtime `bytes-aes256-gcm-siv-{seal,open}` modeled in `ct_taint_test.aln`; pure-Alien GCM-SIV per-nonce key derivation, POLYVAL, tag block, and little-endian CTR pass CT-taint on both targets (`crypto_safe_static_test.aln`). Affine `AeadStream`/`AeadOpenStream` handles are `SecretSlot`-backed and wiped on close/final
  - **Lean 4:** None
  - **Tests:** RFC 8452 C.2 / C.3 vectors, 840 OpenSSL `AES-256-GCM-SIV` checks, stream wire-format KATs, 12 compile-time misuse rejections (uniqueness and nominal key types)
  - **Known boundaries:** Uniqueness stops accidental nonce reuse, not deliberate re-wrapping of the opaque state in a fresh record literal; one stream per `(key, alg, role, context)`
- **X25519:**
  - **Standard:** RFC 7748
  - **Code (lines):** [`lib/crypto_field25519.aln`](../../../lib/crypto_field25519.aln) (511), [`lib/crypto.aln`](../../../lib/crypto.aln), [`lib/acr_tls_mods/acr_tls.aln`](../../../lib/acr_tls_mods/acr_tls.aln) (1,981)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Fixed 255-step ladder with masked swaps; CT low-order rejection; `acr_tls` base uses a masked comb. The native ladder caller passes CT-taint on both targets using the `i64-vec-ecc` summary; Wasm32 keeps the pure Alien field path
  - **Lean 4:** `Field25519Proofs` (model, 132), `Field25519ExtractedProof` (extraction, 72)
  - **Tests:** RFC 7748 1,000-iteration, OpenSSL diff (`x25519`, `x25519_base`), Wycheproof corpus (all low-order encodings, twist points, `u >= p`), `dudect`
- **Ed25519:**
  - **Standard:** RFC 8032
  - **Code (lines):** [`lib/crypto.aln`](../../../lib/crypto.aln), [`lib/crypto_scalar25519.aln`](../../../lib/crypto_scalar25519.aln) (185), [`lib/acr_tls_mods/acr_tls.aln`](../../../lib/acr_tls_mods/acr_tls.aln)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Masked fixed-base comb; scalar `mod L` (`ed-reduce64-ct`, `ed-scalar-muladd-ct`, `ed-scalar-lt-l-ct`) passes CT-taint; verification vartime on public data
  - **Lean 4:** `Ed25519Proofs` (model, 71), `Scalar25519ExtractedProof` (extraction, 23)
  - **Tests:** 3,047 scalar checks, OpenSSL diff (sign/verify/pub, TLS variants), Wycheproof corpus (S >= L, small-order and non-canonical A / R, lengths), `dudect`
  - **Known boundaries:** Native signing uses the ECC VM's masked table scan. The `fp-*` field code and test-only `EdPoint` formulas also pass CT-taint
- **ECDSA P-256 (sign, keygen, verify):**
  - **Standard:** FIPS 186-4, RFC 6979
  - **Code (lines):** [`lib/secret_mods/crypto_p256.aln`](../../../lib/secret_mods/crypto_p256.aln), re-exported by [`lib/pki_mods/x509_crypto.aln`](../../../lib/pki_mods/x509_crypto.aln), delegated from [`lib/acr_tls_mods/acr_tls_crypto.aln`](../../../lib/acr_tls_mods/acr_tls_crypto.aln)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Precomputed fixed-base comb (masked full-table scans, exception-free mixed additions), complete formulas for the final combination, allocation-free fixed-limb Montgomery mod `p` and `n`, constant-time safegcd inversions; the limb helpers, the masked comb-table scans, the comb digit recoding, the 5-limb reductions, the field and scalar Montgomery arithmetic, both safegcd inversions (divstep kernel and `i64-vec` batch updates) and the whole fixed-base comb scalar multiplication (`comb-mul`, points as 16-lane `i64-vec`s) pass CT-taint on both targets
  - **Lean 4:** `P256ExtractedProof` (extracted field add/sub/neg, Montgomery mul/sq and square root, scalar add/mul/neg/reduce, range checks, masks)
  - **Tests:** OpenSSL diff (`ecdsa_p256_*`), RFC 6979 vectors, [`tests/crypto/p256_fast_test.aln`](../../../tests/crypto/p256_fast_test.aln) (comb vs reference ladder, table provenance, edge cases), Wycheproof corpus (range, DER, key and extreme-scalar classes on both verifiers), linked `dudect` (key derivation, signing)
  - **Known boundaries:** Verify is variable-time wNAF on public data
- **RSA PKCS#1 v1.5 / PSS verify:**
  - **Standard:** RFC 8017
  - **Code (lines):** [`lib/pki_mods/x509_crypto.aln`](../../../lib/pki_mods/x509_crypto.aln), [`lib/acr_tls_mods/acr_tls_crypto.aln`](../../../lib/acr_tls_mods/acr_tls_crypto.aln)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Public-key only (no RSA private operations). Not applicable
  - **Lean 4:** None (uncoupled `TlsAndAsn1Proofs` RSA padding models retired in Wave B; covered by executable OpenSSL diff, Bleichenbacher hostile suite, and Wycheproof-style corpus below)
  - **Tests:** OpenSSL diff (`rsa_pkcs1_verify`, `rsa_pss_verify`), Bleichenbacher hostile suite, Wycheproof corpus (DigestInfo, padding, salt, trailer, range and exponent classes on both verifiers)
  - **Known boundaries:** `3 <= e < 2^32`, 16,384-bit cap
- **ML-KEM-512/768/1024:**
  - **Standard:** FIPS 203
  - **Code (lines):** [`lib/crypto_mlkem.aln`](../../../lib/crypto_mlkem.aln) (583), [`lib/crypto_mlkem_ntt.aln`](../../../lib/crypto_mlkem_ntt.aln) (770), `i64-vec-ntt` & `i64-vec-pqmul` builtins (`k = 1..4`)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Barrett/Montgomery/`fqmul`/`compress-d`/`decompress-d` and full NTT/INTT pass CT-taint; the FO implicit-rejection compare and masked select pass CT-taint; the decapsulation core over the `DecapsKey` struct (K-PKE decryption with the secret `s` field, `G(m' || H(ek))`, `J(z || c)` and the FO select) passes field-sensitively across `k = 2` (ML-KEM-512) and `k = 3` (ML-KEM-768); selected coefficient kernels of encryption and re-encryption pass on their own (`ct_kem_specs.aln`), but not whole encryption or the `cbd-vec` noise loop, and `ct_trace_test.aln` compares execution traces of whole decapsulation, from key bytes and from the seed
  - **Lean 4:** `MlKemProofs` (model, 123), `MlKemNttExtractedProof` (extracted arithmetic and coefficient round trip)
  - **Tests:** 194 KAT/unit checks (`pqc_mlkem_test.aln`), range and count checks of the exported loops (`crypto_builtin_guard_test.aln`), 42,608-check SHA-3 / ML-KEM-512/768/1024 / hybrids driver (`diff_pqc_openssl.aln`, 468 ML-KEM OpenSSL checks + 42,074 SHA-3/SHAKE + 66 hybrid checks), 340-check ACVP-style suite (`acvp_pqc_kat_test.aln`: boundary seeds, Section 7.2 modulus checks, `H(ek)` mismatch, FO rejection KATs), `pqc_simd_parity_test.aln` (`k = 1..4` pqmul & expanded keys), linked `dudect` (ML-KEM-768 valid vs FO rejection)
- **ML-DSA-44/65/87:**
  - **Standard:** FIPS 204
  - **Code (lines):** [`lib/crypto_mldsa.aln`](../../../lib/crypto_mldsa.aln), [`lib/crypto_mldsa_ntt.aln`](../../../lib/crypto_mldsa_ntt.aln)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Oblivious `ExpandS` / `SampleInBall` compaction, combined reject mask; reductions, hints, NTT, the allocation-free `decompose-ct` signing uses, the combined reject mask, hint generation and both oblivious compactions pass CT-taint; verify vartime
  - **Lean 4:** `MlDsaNttExtractedProof` (92 extracted theorems: arithmetic, masks, coefficient round trip, and canonical FIPS 204 hint decoding; retired uncoupled `MlDsaProofs`)
  - **Tests:** 1,080 checks on x86-64 and AArch64 (945 OpenSSL), ACVP-style suite (contexts 0 / 4 / 255 / 256 bytes, hint and `z` bound encodings)
  - **Known boundaries:** The signing kernels are audited through probes, also over a field-sensitive `SignState` (secret `s1` / `s2` / `t0`, public `A` and `Params`); the rejection-loop driver itself is not
- **SLH-DSA (all 12 SHA2 / SHAKE parameter sets, Pure + Pre-Hash `HashSLH-DSA`):**
  - **Standard:** FIPS 205
  - **Code (lines):** [`lib/secret_mods/crypto_slhdsa.aln`](../../../lib/secret_mods/crypto_slhdsa.aln) (367), [`lib/secret_mods/crypto_slhdsa_hash.aln`](../../../lib/secret_mods/crypto_slhdsa_hash.aln) (464), [`lib/secret_mods/crypto_slhdsa_internal.aln`](../../../lib/secret_mods/crypto_slhdsa_internal.aln) (781), opt-in [`lib/secret_mods/crypto_slhdsa_secret.aln`](../../../lib/secret_mods/crypto_slhdsa_secret.aln) (75)
  - **Capability:** `--caps none` (core), `!ffi` (opt-in `crypto_slhdsa_secret`)
  - **Constant-time status / CT-taint:** 4-lane AVX2 Keccak (`PRF4`/`F4`/`H4`); **20/20** CT-taint checks across x86-64 and AArch64 (`tests/crypto/constant_time/slhdsa_ct_taint_test.aln`: 4 production kernels + `slh-prf` + 3 negative controls)
  - **Lean 4:** `SlhDsaExtracted` (14 `AlienNative` bridges) + `SlhDsaExtractedProof` (11 extracted proofs, 11/11 live-mutant-bound incl. missing cross-word carry kill, `0 sorry`, `0 axiom`; retired uncoupled `SlhDsaProofs`)
  - **Tests:** **344/344** bit-exact OpenSSL 3.5.9 differential checks ([`tests/crypto/openssl_diff/diff_slhdsa_openssl.aln`](../../../tests/crypto/openssl_diff/diff_slhdsa_openssl.aln)) + 18 standalone offline KATs and exhaustive 96-pair `(ParamSet x PreHash)` matrix ([`tests/crypto/pqc/slhdsa_test.aln`](../../../tests/crypto/pqc/slhdsa_test.aln))
  - **Known boundaries:** Pure + Pre-Hash `HashSLH-DSA` over all 12 standardized parameter sets (`SHA2`/`SHAKE` `{128,192,256}{s,f}`)
- **HPKE + X-Wing:**
  - **Standard:** RFC 9180, `0x647A`
  - **Code (lines):** [`lib/crypto_hpke.aln`](../../../lib/crypto_hpke.aln) (1,052)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Composition of the primitives above
  - **Lean 4:** None
  - **Tests:** 121 checks (all 4 modes + X-Wing KATs), 485-check bidirectional differential against an independent Pure-Alien + OpenSSL RFC 9180 / X-Wing oracle (4 modes x AES-128-GCM / AES-256-GCM / ChaCha20-Poly1305)
  - **Known boundaries:** OpenSSL has no HPKE API, so the oracle is a reference implementation over OpenSSL primitives
- **TLS 1.3 (+ `X25519MLKEM768`, ML-DSA certs, PSK):**
  - **Standard:** RFC 8446, `0x11EC`, `0x0904`-`0x0906`
  - **Code (lines):** [`lib/acr_tls_mods/acr_tls.aln`](../../../lib/acr_tls_mods/acr_tls.aln) (1,981), [`acr_tls_msg.aln`](../../../lib/acr_tls_mods/acr_tls_msg.aln) (1,048), [`acr_tls_asn1.aln`](../../../lib/acr_tls_mods/acr_tls_asn1.aln) (1,080), [`acr_tls_psk.aln`](../../../lib/acr_tls_mods/acr_tls_psk.aln) (366), [`acr_tls_pqc.aln`](../../../lib/acr_tls_mods/acr_tls_pqc.aln) (118), [`acr_tls_vault.aln`](../../../lib/acr_tls_mods/acr_tls_vault.aln) (87), [`acr_grpc_tls.aln`](../../../lib/acr_tls_mods/acr_grpc_tls.aln) (366)
  - **Capability:** `!io !fs-ro !actors` (`--acr`)
  - **Constant-time status / CT-taint:** Inherits primitive status; Finished/binder compares use `bytes-ct-eq`. Not audited
  - **Lean 4:** `TlsQuicKeyScheduleExtractedProof` (33 extracted theorems: suite widths, record sequence/limit guards, and QUIC key-schedule invariants) and `TlsSansIoExtractedProof` (32 extracted theorems: cipher/ctag bijection, single-HRR stage guard, record-length bounds, PQ hybrid KEX groups); retired uncoupled `TlsAndAsn1Proofs` and `QuicTlsStateProofs` (see [Section 4](#4-lean-4-proof-inventory-extraction-vs-reference-model))
  - **Tests:** `t63` (x86-64 `-O1`/`-O2`, AArch64), `t62`, `t_m4_tls_hardening`, `t34` mTLS, live OpenSSL interop
  - **Known boundaries:** No 0-RTT; no composite certs; opt-in `SecretBuf` vaults ([`acr_tls_vault.aln`](../../../lib/acr_tls_mods/acr_tls_vault.aln)) hold ticket keys, client tickets and single-use handshake seeds, while the live connection keeps GC-string copies of its traffic secrets (dropped, not wiped)
- **QUIC v1 (+ hybrid, AES-256-GCM-SHA384, ML-DSA, HW AEAD):**
  - **Standard:** RFC 9000/9001 subset
  - **Code (lines):** [`lib/acr_tls_mods/acr_quic.aln`](../../../lib/acr_tls_mods/acr_quic.aln) (2,000), [`acr_quic_crypto.aln`](../../../lib/acr_tls_mods/acr_quic_crypto.aln) (868), [`acr_quic_wire.aln`](../../../lib/acr_tls_mods/acr_quic_wire.aln) (1,172), [`acr_quic_cc.aln`](../../../lib/acr_tls_mods/acr_quic_cc.aln) (323), [`acr_quic_pqc.aln`](../../../lib/acr_tls_mods/acr_quic_pqc.aln) (55)
  - **Capability:** `!io !fs-ro !actors` (`--acr`)
  - **Constant-time status / CT-taint:** Zero-share checks with `ct-eq`; header protection rows in linked `dudect`. Not audited
  - **Lean 4:** `TlsQuicKeyScheduleExtractedProof` (33 extracted theorems: AEAD limits, replay window, nonce injectivity, and counter updates), `QuicKeyUpdateExtractedProof` (4 extracted theorems: RFC 9001 s6.2 `sku-can-initiate-phase-ok` initiation guard with 3 live phase-mismatch, ACK, and first-TX-PN floor mutants), `TlsSansIoExtractedProof` (extracted QUIC spaces and `bswap32`), and `QuicH2Safety` (model, in [`bench/verify/acr/`](../../../bench/verify/acr/)); retired uncoupled `QuicTlsStateProofs` and `TlsAndAsn1Proofs`
  - **Tests:** `t64` (111 offline vectors incl. pinned SHA-384 schedule, 11 `SecretBuf` vault checks, 13 live handshakes incl. ML-DSA-44/65/87 with key updates, 4 OpenSSL PQ / AES-256-GCM-SHA384 interop, `ALIEN_NO_HW_AEAD=1` child) on x86-64 and AArch64
  - **Known boundaries:** Subset implementation; `SecretBuf` vaults ([`acr_quic_pqc.aln`](../../../lib/acr_tls_mods/acr_quic_pqc.aln)) hold 1-RTT secrets of either hash, but the connection actor's own GC-string copies are dropped, not wiped; the hybrid ML-KEM seed and X25519 scalar are HKDF-derived from one CSPRNG X25519 scalar under distinct labels
- **ASN.1 / X.509 / PEM:**
  - **Standard:** X.690, RFC 5280/6125/7468
  - **Code (lines):** [`lib/asn1.aln`](../../../lib/asn1.aln) (1,434), [`x509.aln`](../../../lib/pki_mods/x509.aln) (1,510), [`x509_ext.aln`](../../../lib/pki_mods/x509_ext.aln) (1,137), [`x509_verify.aln`](../../../lib/pki_mods/x509_verify.aln) (421), [`pem.aln`](../../../lib/pem.aln) (416)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** Public-data parsing with byte, depth and node bounds
  - **Lean 4:** `Asn1DerExtractedProof` (9 extracted theorems over live `lib/asn1.aln` `between?`, `integer-ok?`, and `bit-string-ok?`, incl. full signed two's-complement canonical uniqueness `asn1_integer_ok_p_canonical_unique`, manual conditional `AlienNative` bridges, and 9 live semantic mutants binding every public semantic theorem; plus distinct zero-alloc codec [`Asn1CheckedProof`](../../../bench/verify/asn1_checked/Asn1CheckedProof.lean); retired uncoupled `TlsAndAsn1Proofs`)
  - **Tests:** Hostile PKI suite (65,000 mutants), Wycheproof corpus DER / key classes, live OpenSSL oracle
  - **Known boundaries:** Parsers are a primary DoS surface
- **ML-DSA X.509:**
  - **Standard:** LAMPS ML-DSA certs
  - **Code (lines):** [`lib/pki_mods/x509_pqc.aln`](../../../lib/pki_mods/x509_pqc.aln) (367)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** `both` keys checked with `ct-eq`
  - **Lean 4:** None
  - **Tests:** `pqc_x509_ssh_test` at `-O1`/`-O2` with live OpenSSL
- **JWT / JWKS / OTP:**
  - **Standard:** RFC 7515-7519, 8037, 8725, 4226, 6238
  - **Code (lines):** [`lib/secret_mods/webauth.aln`](../../../lib/secret_mods/webauth.aln) (1,513), [`lib/secret_mods/webauth_jwks.aln`](../../../lib/secret_mods/webauth_jwks.aln) (515)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** `ct-eq` for HMAC tags; P-256 via `x509_crypto`
  - **Lean 4:** None
  - **Tests:** 96/96 OpenSSL JWKS/JWS on 4 configurations
  - **Known boundaries:** Algorithm-confusion policy is in scope
- **Noise, Post-Quantum Hybrid Noise (Alien profile), age, Argon2, Bech32:**
  - **Standard:** Noise rev 34 XX/IK/NK (all 12 `ChaChaPoly` + `AESGCM` x `SHA256` + `BLAKE2b` suites); Alien-defined PQNoise-style hybrid profile `25519+MLKEM{512,768,1024}` XX/IK/NK (36 suites, not an IETF/Noise-WG standard: XX matches `XXhfs` tokens `pqe`/`ekem`; IK/NK add responder pre-message `pqs` + `skem` and IK m1 puts `se` before `ekem`; XX flight 0 is cleartext and IK/NK flight 0 uses responder static `es`+`skem` without forward secrecy; post-`ekem` flights and completed transport keys have PQ confidentiality and forward secrecy; IK/NK add PQ responder auth via `skem`; XX and IK initiator auth are X25519-only); age v1; RFC 9106; BIP-173/350
  - **Code (lines):** [`noise.aln`](../../../lib/secret_mods/noise.aln) (845), [`noise_pq.aln`](../../../lib/secret_mods/noise_pq.aln) (656), [`age.aln`](../../../lib/age.aln) (548), [`argon2.aln`](../../../lib/argon2.aln) (762), [`bech32.aln`](../../../lib/bech32.aln) (396)
  - **Capability:** `--caps none`
  - **Constant-time status / CT-taint:** `ct_taint_test.aln` audits Noise SHA-256 HKDF, AESGCM nonce/AEAD (`make-aesgcm-nonce` extracted from `lib/secret_mods/noise.aln`), and a chained DH+ML-KEM SHA-256 HKDF+AESGCM composition probe (`ct-noise-pq-mix-seal`), alongside the underlying `lib/crypto.aln` X25519/AEAD and `lib/crypto_mlkem*.aln` primitives (the high-level `lib/secret_mods/noise_pq.aln` state-machine driver and BLAKE2b HKDF path are not directly CT-taint audited); `NoiseSlotTransport` moves live traffic keys into `SecretSlot` (callers should drop prior handshake snapshots and the initial `TransportState`; `noise-slot-rekey-{send,recv}!` passes a transient 32-byte key slice through GC; `noise-slot-encrypt-into` and `noise-slot-decrypt-into!` reuse the `!u8-vec` destination buffer while still allocating a 12-byte nonce string); `noise_pq` omits local static/ephemeral keys (`s`, `e`, `pq-s`, `pq-e-dk`), all expanded matrices, and `ck`/cipher key from completed state snapshots (earlier immutable snapshots are not zeroed in place) and validates FIPS 203 Section 7.2/7.3 ML-KEM keys, X25519 static keypair derivation, and non-zero-product pre-shared remote keys fail-closed; Argon2d data-dependent by spec; Bech32 uniform scanning
  - **Lean 4:** `NoiseExtractedProof` (extracted from `lib/secret_mods/noise.aln`, 28 theorems: 64-bit `inc_nonce_pair` successor/monotonicity/exhaustion, `bswap32` involution and 64-bit AESGCM word-pair injectivity, XX/IK/NK wire overheads)
  - **Tests:** 326 classical Noise/protocol checks (incl. OpenSSL-pinned KATs for all 6 AESGCM suites, wired via `run_pkg_test.aln cryptoproto`) + 826 PQ Noise checks ([`tests/crypto/noise_pq_test.aln`](../../../tests/crypto/noise_pq_test.aln): all 36 suites, bidirectional rekey, 9 OpenSSL-pinned KATs, SecretSlot, exact 65,535 B write+read bounds, `ck` stripping, hostile/downgrade rejections) + 864 live OpenSSL 3.5.9-backed reference implementation-parity checks ([`tests/crypto/openssl_diff/diff_noise_pq_openssl.aln`](../../../tests/crypto/openssl_diff/diff_noise_pq_openssl.aln), same Alien hybrid schedule) + 8,000 hostile inputs + OpenSSL-pinned Wasm32 parity (`noise` and `noise-aesgcm` incl. 32-bit carry)
- **OS CSPRNG, `SecretSlot`, `SecretBuf`, zeroization:**
  - **Standard:** `getrandom(2)`, `arc4random_buf`, `BCryptGenRandom`
  - **Code (lines):** [`src/air/rt/xa_air_rt_w1_data_siv.aln`](../../../src/air/rt/xa_air_rt_w1_data_siv.aln) (`secret-slot-*` builtins + expanded AES-GCM/TLS 1.3 cache), [`src/air/rt/xa_air_rt_w1_data_hmac.aln`](../../../src/air/rt/xa_air_rt_w1_data_hmac.aln) (`secret-slot-quic-1rtt-{seal,open}-into`), [`src/xa_air_rt_w1_sys.aln`](../../../src/xa_air_rt_w1_sys.aln), [`src/xa_air_rt_pal_lib.aln`](../../../src/xa_air_rt_pal_lib.aln), [`src/air/rt/xa_air_rt_pal_ffi.aln`](../../../src/air/rt/xa_air_rt_pal_ffi.aln), [`lib/secret_mods/crypto_secret.aln`](../../../lib/secret_mods/crypto_secret.aln)
  - **Capability:** Pure builtin (`secret-slot-*`, zero `!ffi`), `!fs-ro` (entropy), `!ffi` (`SecretBuf`)
  - **Constant-time status / CT-taint:** `SecretSlot` provides a `262,144 x 128 B` (`32 MiB` demand-paged; `4,096` slots on wasm32) non-moving slab (`MADV_DONTDUMP` + `MADV_WIPEONFORK`) with opaque generation-checked fixnum handles, CAS spinlock, and DSE-immune `store-rel + fence` wipe; integrated into `crypto_safe`, TLS 1.3 (`acr_tls_pqc`, `acr_tls`), gRPC-TLS (`acr_grpc_tls`), and QUIC (`acr_quic_crypto`). No userspace CSPRNG pool; `secret-slot-ct-eq` and `secret-ct-eq` run full-length constant-time compares
  - **Lean 4:** None
  - **Tests:** Live `/proc/self/mem` zero-residue test (`tests/crypto/secret_slot_residue_test.aln`), full CSPRNG/SecretBuf suite incl. AArch64 parity, `mlock` VmLck/`ulimit -l 0` fallback and `--caps none` separation
  - **Known boundaries:** Handshake ephemeral scalars/transcripts and non-slot `str` callers still pass through the GC heap until vaulted (`SecretBuf`/`SecretSlot`)
- **Constant-Time AES-256-CBC, CT PKCS#7, Encrypt-then-MAC & O(1)-Live-State Streaming (`crypto_stream`):**
  - **Standard:** FIPS 197 + NIST SP 800-38A AES-256-CBC, RFC 5652 Section 6.3 PKCS#7, FIPS 180-4 SHA-256, RFC 2104 / RFC 4231 HMAC-SHA256
  - **Code (lines):** [`lib/secret_mods/crypto_stream.aln`](../../../lib/secret_mods/crypto_stream.aln) (510), runtime builtins `bytes-sha256-compress` ([`src/air/rt/xa_air_rt_w1_data_hmac.aln`](../../../src/air/rt/xa_air_rt_w1_data_hmac.aln)) and `bytes-aes256-cbc-{encrypt,decrypt}` ([`src/air/rt/xa_air_rt_w1_data_sha1.aln`](../../../src/air/rt/xa_air_rt_w1_data_sha1.aln)), lazily tree-shaken hardware leaf `rt_aead_aes256_cbc_hw` ([`src/be/x64/xa_be_x64.aln`](../../../src/be/x64/xa_be_x64.aln), [`src/comp/xa_comp_aead_a64.aln`](../../../src/comp/xa_comp_aead_a64.aln))
  - **Capability:** `--caps none` (`0 B` hello-world and non-CBC AOT/ELF/object/ACR binary bloat; the x86-64 JIT trampoline binds all runtime leaves)
  - **Constant-time status / CT-taint:** Extracted `pkcs7-scan-ct`, `pkcs7-pad-len-ct`, `ct-slice`, `ct-cat-slice`, `bytes-sha256-compress`, and `bytes-aes256-cbc-{encrypt,decrypt}` pass `--ct-check` on x86-64 and AArch64 at `-O1`/`-O2` (`ct-slice` avoids 1-byte `sub` interning; `pkcs7-unpad-ct` validates via `pkcs7-pad-len-ct` then branches on validity and allocates the unpadded length, so callers must verify a MAC first); `rt_aead_aes256_cbc_hw` (register-resident AES-NI encrypt + 16-block AVX-512 VAESDEC / 4-block AES-NI / ARMv8 AESE + 4-block AESD/AESIMC decrypt) passes `--ct-leaf` on both targets with full vector/frame wipe; portable software fallback (`ALIEN_NO_HW_AEAD=1`, Wasm32) uses 4-block Boyar-Peralta bitsliced CT AES-256 with stack scrubbing. Encrypt-then-MAC (`aes256-cbc-hmac-sha256-open`) verifies `HMAC-SHA256(mac-key, u64be(len(ad)) || ad || iv || ct)` via `ct-eq` before decrypting and collapses post-MAC padding errors to one uniform error; every CBC encryption requires a fresh, unpredictable 16-byte IV per message; CBC/PKCS#7/EtM payload and wire operations fail closed with `Result::Err` before bulk work past `256 MiB` (`pkcs7-pad-len-ct` inspects only the final 16-byte block in O(1); streaming SHA-256 absorbs arbitrary chunks in `<= 256 MiB` spans up to `2^56 B`, streaming HMAC-SHA256 up to `2^56 - 64 B` total message bytes, and EtM streams `u64be(len(ad)) || ad || iv || ct` within that `2^56 - 64 B` framed HMAC budget, transiently slicing non-full spans via `ct-slice`); streaming CBC `final` omits key/IV from the completed snapshot (earlier snapshots are not zeroed in place; authenticate untrusted streams before acting on decrypted plaintext)
  - **Tests:** 583 checks + 8 large-bounds (`65 MiB` / exact `256 MiB`) checks ([`tests/crypto/crypto_stream_test.aln`](../../../tests/crypto/crypto_stream_test.aln): exhaustive PKCS#7 lengths/bad-vals/256 single-byte mutations, 1-byte non-interning pointer checks, NIST SP 800-38A F.2.5/F.2.6 KATs, EtM tamper/AD-IV separation/uniform wrong-`enc-key` error, FIPS 180-4 & RFC 4231 streaming KATs, arbitrary chunk splits, 4 MiB O(1)-live-state stream gated at `PEAK_LIVE <= 64 KiB` under `--gc-size 65536 --gc-stats`, plus `256 MiB + 16 B` valid-pad/valid-EtM `mmap-file` over-ceiling rejection with exact error assertions and `256 MiB + 65 B` multi-span SHA-256/HMAC checks; wired in `run_pkg_test crypto` across `-O1`, `-O2 --verify-ir`, GC64K, AES-NI-only, x86-64 SW, AArch64 QEMU HW/SW, and standalone x86-64/AArch64/Wasm32 single-builtin link regressions; plus Wasm32 web/WASI in `wasm32_crypto_test.aln`) + 720 live OpenSSL 3.5.9 differential checks across HW and SW modes ([`tests/crypto/openssl_diff/diff_crypto_stream_openssl.aln`](../../../tests/crypto/openssl_diff/diff_crypto_stream_openssl.aln), HMAC keys `0..200 B`) + dynamic/first-class closure traps (`crypto_builtin_guard_test.aln`)
- **Signal XEdDSA (`crypto_xeddsa`, XEd25519 rev. 2016-10-20):**
  - **Code (lines):** [`lib/secret_mods/crypto_xeddsa.aln`](../../../lib/secret_mods/crypto_xeddsa.aln) (341, pure `--caps none --strict-types`, zero `src/` changes, reusing `crypto_field25519` BMI2+ADX ECC-VM comb and `crypto_scalar25519` CT scalar math; strict profile: RFC 7748 clamping, mandatory fresh secret 64-byte random `nonce64`, canonical `u < p - 1`, strict `s < L`, cofactorless non-torsion `A`/`R`, explicit `268,435,328 B` API message ceiling returning `Err`/`false` in O(1); contiguous SHA-512 transcript materialization uses `~2-3 * len(msg)` peak live heap, so constrained targets such as default `wasm32-web` can hit a runtime OOM trap well below `268,435,328 B` and callers should bound untrusted inputs or sign a fixed-size domain-separated pre-hash)
  - **CT-taint:** End-to-end `xeddsa-sign` (secret private key, secret message, secret 64-byte nonce; public message length) audited at AIR-L Level A + post-RA MIR Level B on x86-64 and AArch64 (`-O1`, `-O2`) in `ct_taint_test.aln` with positive PASS and negative branch control. Closure-backed `XEd25519SignKey` (`xed25519-sign-key`/`xed25519-sign`) is outside `--ct-check` because closure creation/dispatch ops are unmodeled, and shares the same audited `xeddsa-sign-core`.
  - **Tests:** 61 checks ([`tests/crypto/crypto_xeddsa_test.aln`](../../../tests/crypto/crypto_xeddsa_test.aln): 12 keys covering both Edwards sign bits, RFC 7748 `u = 9` <-> Ed25519 `B` including sign-bit-1 Edwards conversion, RFC 8032 `ed25519-verify` cross-check, opaque typed keys, and hostile rejections for `u >= p`, `u = p - 1`, `y = p`, `-0`, torsion, twists, `s = L`, malleable `s0 + L`, and wrong lengths across `-O1`, `-O2`, GC64K, AArch64 QEMU, and Wasm32) + 304 live OpenSSL 3.5.9 `X25519` + `Ed25519` and sparse `268,435,329 B` oversized-message O(1) bounds differential checks paired with a genuine valid signature ([`tests/crypto/openssl_diff/diff_crypto_xeddsa_blake3.aln`](../../../tests/crypto/openssl_diff/diff_crypto_xeddsa_blake3.aln))
- **BLAKE3 (`crypto_blake3`, official spec 2021-11-02):**
  - **Code (lines):** [`lib/secret_mods/crypto_blake3.aln`](../../../lib/secret_mods/crypto_blake3.aln) (890, pure `--caps none --strict-types`, zero `src/` changes, zero `crypto.aln` transitive dependency: imports only `result` and `ct`; persistent cons-list CV stack with amortized O(1) chunk merges; non-printable `(i64-vec 16)` block buffer redacting buffered key material/CVs from `str`/`format-sexp`; `0 <= offset <= 2^60 - 1`; single-call `outlen <= 256 MiB` requiring `~2 * outlen` live heap, so constrained targets such as default `wasm32-web` stream bounded chunks from `blake3-root-output` + `blake3-output-read`, with host/Wasm OOM trapping rather than returning `Err`)
  - **CT-taint:** End-to-end `blake3-keyed`, `blake3-keyed-xof` (48 B + 131 B), `blake3-derive-key` (32 B + 48 B + 131 B), and `blake3-keyed-verify` (secret key/message/tag/IKM; public message and output lengths) audited at AIR-L Level A + post-RA MIR Level B on x86-64 and AArch64 (`-O1`, `-O2`) in `ct_taint_test.aln` with positive PASS and negative branch control. Streaming `Blake3State`/`Blake3Output` paths (`blake3-init-keyed`, `blake3-init-derive-key`, `blake3-update`, `blake3-finalize*`, `blake3-root-output`, `blake3-output-read`) are outside `--ct-check` because struct-level taint merges public length/counter metadata with secret CVs, and rest on manual inspection and shared ARX cores.
  - **Tests:** 145 checks ([`tests/crypto/crypto_blake3_test.aln`](../../../tests/crypto/crypto_blake3_test.aln): official 131-byte `test_vectors.json` hash/keyed/derive_key KATs `0..2,049 B`, streaming chunking parity `1..1,025 B` across `0..9,217 B`, non-destructive finalize + continue, bounded chunked `blake3-output-read` slices, independently pinned high-offset seeks across `2^32 - 1 -> 2^32` carry, `2^40 + 17`, `2^60 - 65`, and max `2^60 - 1`, pinned 2,050-byte multi-chunk `derive_key` KAT, `str`/`format-sexp` secret-redaction checks, O(1) invalid-`outlen`/`outlen=0` bounds, and 4 MiB O(1)-live-state streaming gated at `PEAK_LIVE <= 64 KiB` (`33,944 B` on x86-64 `-O2`) under GC64K across `-O1`, `-O2`, GC64K, AArch64 QEMU, and Wasm32) + 420 official-vector-anchored top-down recursive Merkle-tree differential checks ([`tests/crypto/openssl_diff/diff_crypto_xeddsa_blake3.aln`](../../../tests/crypto/openssl_diff/diff_crypto_xeddsa_blake3.aln))
- **CT-taint verifier (assurance tool):**
  - **Standard:** n/a
  - **Code (lines):** [`tools/ir_verify/xa_irv_ct_air.aln`](../../../tools/ir_verify/xa_irv_ct_air.aln) (2,676), [`xa_irv_ct.aln`](../../../tools/ir_verify/xa_irv_ct.aln) (2,759), [`xa_irv_ct_a64.aln`](../../../tools/ir_verify/xa_irv_ct_a64.aln) (1,173), leaf auditor [`xa_irv_ct_leaf.aln`](../../../tools/ir_verify/xa_irv_ct_leaf.aln) and [`xa_irv_ct_leaf_a64.aln`](../../../tools/ir_verify/xa_irv_ct_leaf_a64.aln)
  - **Capability:** Tool
  - **Constant-time status / CT-taint:** A false PASS here undermines every CT-taint and `--ct-leaf` row above
  - **Lean 4:** None
  - **Tests:** 4,232 CT-taint + 20 SLH-DSA + 57 user-ergonomics + 53 `crypto_safe` static checks; 1,010 CT-leaf suite checks (`671` ELF/object/negative + `1` JIT fuel + `338` synthetic `--ct-leaf-hex`) on both targets, plus 123 leaf-audit unit regressions in `alien-ir-verify --selftest`
  - **Known boundaries:** Soundness review requested

## 4. Lean 4 Proof Inventory: Extraction vs Reference Model

The proof gate runs `./bench/verify/run_verify.aln --verify-acr-file <file>` on every file (`Init`/`Std` imports only, exact project-module allowlist, `lean -DwarningAsError=true`, one audited `#print axioms` per public theorem). Counts are the gate's own public-theorem counts.

- **Extraction-grounded** files state theorems about Lean definitions that `alien-lean` generated from the shipped `.aln` source. The bridge modules are re-extracted on every gate run and any stale or hand-edited byte fails. They model the source arithmetic (including 61-bit fixnum wrapping) on the stated input ranges, **not** the compiled machine code or its timing.
- **Reference-model** files state theorems about Lean definitions written by hand to mirror the shipped algorithm. A divergence between model and code would not be caught by Lean; it is covered only by tests and review.

- **[`AlienPrelude.lean`](../../../bench/verify/AlienPrelude.lean):**
  - **Lines:** 2,453
  - **Public theorems:** 107
  - **Kind:** Shared extraction prelude
  - **What it covers:** Shared `alien-lean` value model, 61-bit fixnum wrapping, bitwise/shift, and container lemmas imported once by all 14 extraction bridges
- **[`AlienTypedPrelude.lean`](../../../bench/verify/AlienTypedPrelude.lean):**
  - **Lines:** 2,120
  - **Public theorems:** 339
  - **Kind:** Shared typed extraction prelude
  - **What it covers:** Native `Int64`/`Bool` fixnum arithmetic, shifts, and `AlienNative`-to-`AVal` bridge lemmas imported by `--typed` extracted modules
- **[`Field25519Extracted.lean`](../../../bench/verify/crypto/Field25519Extracted.lean):**
  - **Lines:** 193
  - **Public theorems:** 2 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** `alien-lean --typed` output for `lib/crypto_field25519.aln`
- **[`Field25519ExtractedProof.lean`](../../../bench/verify/crypto/Field25519ExtractedProof.lean):**
  - **Lines:** 489
  - **Public theorems:** 72
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** Field limb arithmetic over the extracted definitions
- **[`Scalar25519Extracted.lean`](../../../bench/verify/crypto/Scalar25519Extracted.lean):**
  - **Lines:** 42
  - **Public theorems:** 0 (empty `AlienNative` namespace; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** `cond-add-l`, `sub-l-borrow`, `muladd-inner` from `crypto_scalar25519.aln`
- **[`Scalar25519ExtractedProof.lean`](../../../bench/verify/crypto/Scalar25519ExtractedProof.lean):**
  - **Lines:** 455
  - **Public theorems:** 23
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** CT `s < L` borrow chain, canonical `[0, L)` output, overflow-free diagonals
- **[`MlKemNttExtracted.lean`](../../../bench/verify/crypto/MlKemNttExtracted.lean):**
  - **Lines:** 266
  - **Public theorems:** 6 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** `mlkem-q` / Montgomery / Barrett / `fqmul` / `compress-d` / `decompress-d`
- **[`MlKemNttExtractedProof.lean`](../../../bench/verify/crypto/MlKemNttExtractedProof.lean):**
  - **Lines:** 731
  - **Public theorems:** 57
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** The `mlkem-q` accessor pinned to 3329 in the Barrett proof, exact reduction with ranges, FIPS 203 compression, and full seven-layer forward/inverse coefficient round trip with Montgomery normalization
- **[`MlDsaNttExtracted.lean`](../../../bench/verify/crypto/MlDsaNttExtracted.lean):**
  - **Lines:** 476
  - **Public theorems:** 8 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Scalar FIPS 204 arithmetic and canonical hint-decoding source slice
- **[`MlDsaNttExtractedProof.lean`](../../../bench/verify/crypto/MlDsaNttExtractedProof.lean):**
  - **Lines:** 2,680
  - **Public theorems:** 92
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** Full eight-layer forward/inverse coefficient round trip with Montgomery normalization, Power2Round, both Decompose parameter sets, bounded hint round trips, norm and reject masks, and canonical FIPS 204 hint decoding (strict ascending per-row indices, nondecreasing bounded endpoints, zero-padded tail, cumulative weight `<= omega`)
- **[`P256Extracted.lean`](../../../bench/verify/crypto/P256Extracted.lean):**
  - **Lines:** 670
  - **Public theorems:** 4 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Macro-expanded field and scalar limbs, including multiplication and squaring
- **[`P256ExtractedProof.lean`](../../../bench/verify/crypto/P256ExtractedProof.lean):**
  - **Lines:** 2,994
  - **Public theorems:** 70
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** Field addition, subtraction, negation, canonicalization, overflow-free Montgomery multiplication and squaring on loose operands below `4p`, SafeGCD `divsteps_26_invariants`, scalar addition, negation, reduction and the product modulo N, zero and range tests, masks, and the square root chain: it returns a root of every square, and squaring the result and comparing accepts exactly the squares
- **[`AesCtExtracted.lean`](../../../bench/verify/crypto/AesCtExtracted.lean):**
  - **Lines:** 240
  - **Public theorems:** 5 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Bitsliced AES core of `crypto_aes_ct.aln`
- **[`AesCtExtractedProof.lean`](../../../bench/verify/crypto/AesCtExtractedProof.lean):**
  - **Lines:** 641
  - **Public theorems:** 67
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** 113-gate S-box equals FIPS 197 S-box, MixColumns, ShiftRows, `rcon-next`
- **[`Poly1305Extracted.lean`](../../../bench/verify/crypto/Poly1305Extracted.lean):**
  - **Lines:** 33
  - **Public theorems:** 0 (imports `AlienPrelude`)
  - **Kind:** Extraction bridge
  - **What it covers:** Poly1305 clamp, multiply-reduce and freeze limbs of `crypto.aln`
- **[`Poly1305ExtractedProof.lean`](../../../bench/verify/crypto/Poly1305ExtractedProof.lean):**
  - **Lines:** 301
  - **Public theorems:** 37
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** RFC 8439 clamp, no 61-bit overflow, congruence mod `2^130 - 5`, canonical freeze
- **[`ChaChaGhashExtracted.lean`](../../../bench/verify/crypto/ChaChaGhashExtracted.lean):**
  - **Lines:** 84
  - **Public theorems:** 0 (imports `AlienPrelude`)
  - **Kind:** Extraction bridge
  - **What it covers:** ChaCha20 quarter-round macro of `crypto.aln`, software GHASH carry-less multiply and GCM reduction of `crypto_hpke.aln`
- **[`ChaChaGhashExtractedProof.lean`](../../../bench/verify/crypto/ChaChaGhashExtractedProof.lean):**
  - **Lines:** 1,637
  - **Public theorems:** 55
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** Quarter round for every u32 input (fixnum bounds, both inverse laws, RFC 8439 2.3.2 block via the model schedule); exact Karatsuba GHASH multiplication and reduction mod `x^128 + x^7 + x^2 + x + 1` for every pair of 128-bit operands
- **[`TlsQuicKeyScheduleExtracted.lean`](../../../bench/verify/crypto/TlsQuicKeyScheduleExtracted.lean):**
  - **Lines:** 762
  - **Public theorems:** 10 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Source slices from `lib/acr_tls_mods/acr_tls*.aln` and `lib/acr_tls_mods/acr_quic*.aln`
- **[`TlsQuicHelpersExtractedProof.lean`](../../../bench/verify/crypto/TlsQuicHelpersExtractedProof.lean):**
  - **Lines:** 489
  - **Public theorems:** 13
  - **Kind:** **Extraction** (`-- @alien-proof: proof-of-extracted`)
  - **What it covers:** Exact results of `bytes-ct-eq`, the big-endian u24 and u32 encoders, the u24 decoder and its round trip, and the cipher and classic-only fields of the QUIC preference word. It does not cover the timing of `bytes-ct-eq` or negative decoder offsets
- **[`TlsQuicKeyScheduleExtractedProof.lean`](../../../bench/verify/crypto/TlsQuicKeyScheduleExtractedProof.lean):**
  - **Lines:** 1,022
  - **Public theorems:** 33
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** TLS suite widths, record sequence/limit guards, and key-schedule invariants; QUIC replay-floor and interval logic, reserved-bit guards, nonce injectivity, and AEAD counter updates that preserve the remaining key-update state
- **[`TlsSansIoExtracted.lean`](../../../bench/verify/crypto/TlsSansIoExtracted.lean):**
  - **Lines:** 921
  - **Public theorems:** 30 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Pure sans-I/O TLS 1.3 (HRR/mTLS/record/suite/limit) and QUIC (`bswap32`, `MAX_HS_BUF`, spaces) slices from [`lib/acr_tls_mods/acr_tls_sansio_core.aln`](../../../lib/acr_tls_mods/acr_tls_sansio_core.aln) and [`lib/acr_tls_mods/acr_quic_sansio_core.aln`](../../../lib/acr_tls_mods/acr_quic_sansio_core.aln)
- **[`TlsSansIoExtractedProof.lean`](../../../bench/verify/crypto/TlsSansIoExtractedProof.lean):**
  - **Lines:** 446
  - **Public theorems:** 32
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** Cipher-suite/ctag bijection, RFC 8446 single-HRR stage guard and 8-stage distinctness (incl. `HRR_SENT` and `CR_DONE`), outer record-length bounds, PQ hybrid KEX group distinctness, `MAX_HS_BUF` equality, and QUIC RFC 9001 `bswap32` involution/injectivity and zero-hi XOR identity
- **[`NoiseExtracted.lean`](../../../bench/verify/crypto/NoiseExtracted.lean):**
  - **Lines:** 240
  - **Public theorems:** 5 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Pure Noise Protocol Framework rev 34 slices from `lib/secret_mods/noise.aln`
- **[`NoiseExtractedProof.lean`](../../../bench/verify/crypto/NoiseExtractedProof.lean):**
  - **Lines:** 610
  - **Public theorems:** 28
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** Section 3 message/tag budget (`65519 + 16 = 65535`), cipher/hash/SecretSlot mappings, 64-bit nonce validity and `2^64 - 1` exhaustion guard, `bswap32` involution and 64-bit AESGCM word-pair injectivity, raw `AVal` `inc_nonce_pair` exact arithmetic successor across the 32-bit carry boundary, and exact XX/IK/NK handshake wire overheads (`make-aesgcm-nonce` serialization and `advance-nonce` wrapper are covered by differential tests)
- **[`SlhDsaExtracted.lean`](../../../bench/verify/crypto/SlhDsaExtracted.lean):**
  - **Lines:** 606
  - **Public theorems:** 14 (`AlienNative` bridges; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Pure FIPS 205 SLH-DSA Table 2 parameter sets, ADRS domain tags, Section 10.2.2 pre-hash guards, split-64 `TreeIdx` step arithmetic, `bswap32-fx`, message-size ceilings, and CT 4-lane bit-packers from `lib/secret_mods/crypto_slhdsa_hash.aln`, `lib/secret_mods/crypto_slhdsa.aln`, and `lib/secret_mods/crypto_slhdsa_internal.aln`
- **[`SlhDsaExtractedProof.lean`](../../../bench/verify/crypto/SlhDsaExtractedProof.lean):**
  - **Lines:** 1,553
  - **Public theorems:** 11 (11/11 claim-specific live semantic mutant kills)
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** All 7 ADRS domain tags (`0..6`), exact per-set FIPS 205 Table 2 correspondence for all 12 standardized parameter sets in raw `AVal` and `_typed` (pinning every field `n, h, d, h', a, k, len1, len2, wots_len, m, ka_bytes, tree_bytes, leaf_bytes, pk_bytes, sk_bytes, sig_bytes`, family/Cat-1 flags, canonical names, NIST OIDs, algebraic identities, SHA2/SHAKE parity, and name/OID injectivity), all 8 pre-hash algorithms & 96 `(ParamSet, PreHash)` `>= 8*n`-bit guards, split-64 `TreeIdx` 64-bit div/mod soundness + universal fix61 `AlienNative` bridges, `bswap32_fx` involution/injectivity, message ceilings `< 64 MiB`, and CT 4-lane bit-packer raw `AVal` bridges & injectivity (`0 sorry`, `0 axiom`, `0 maxRecDepth`)
- **[`Asn1DerExtracted.lean`](../../../bench/verify/crypto/Asn1DerExtracted.lean):**
  - **Lines:** 57
  - **Public theorems:** 1 (`AlienNative` bridge; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Pure X.690 DER primitive validator slice (`between?`, `integer-ok?`, `bit-string-ok?`) mechanically extracted from unmodified [`lib/asn1.aln`](../../../lib/asn1.aln)
- **[`Asn1DerExtractedProof.lean`](../../../bench/verify/crypto/Asn1DerExtractedProof.lean):**
  - **Lines:** 945
  - **Public theorems:** 9 (3/3 roots live-mutant-bound via 9 claim-specific mutants covering all 5 public semantic DER INTEGER theorems, `between?`, and `bit-string-ok?`)
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** Exact inclusive `between?` bounds, exact X.690 s8.3 minimal signed DER INTEGER acceptance over live `integer-ok?` (rejecting empty spans, redundant leading `0x00`, and redundant `0xFF` sign extension), full signed two's-complement canonical uniqueness (`asn1_integer_ok_p_canonical_unique`), exact X.690 s8.6 DER BIT STRING unused-bit and zero-pad validation over live `bit-string-ok?`, and manual conditional `AlienNative` bridges (`0 sorry`, `0 axiom`, `0 maxRecDepth`)
- **[`QuicKeyUpdateExtracted.lean`](../../../bench/verify/crypto/QuicKeyUpdateExtracted.lean):**
  - **Lines:** 42
  - **Public theorems:** 1 (`AlienNative` bridge; imports `AlienPrelude`, `AlienTypedPrelude`)
  - **Kind:** Typed extraction bridge
  - **What it covers:** Pure RFC 9001 Section 6.2 QUIC 1-RTT Key Update initiation predicate (`sku-can-initiate-phase-ok`) mechanically extracted from [`lib/acr_tls_mods/acr_quic_tx.aln`](../../../lib/acr_tls_mods/acr_quic_tx.aln)
- **[`QuicKeyUpdateExtractedProof.lean`](../../../bench/verify/crypto/QuicKeyUpdateExtractedProof.lean):**
  - **Lines:** 113
  - **Public theorems:** 4 (1/1 root live-mutant-bound via 3 claim-specific mutants)
  - **Kind:** **Extraction** (`-- @alien-proof: extracted`)
  - **What it covers:** Exact RFC 9001 Section 6.2 phase-parity, first-sent-PN, and acknowledgement biconditional in `_typed` and raw `AVal`, no advance before acknowledgement, and immediate re-initiation blocking after local TX phase flip (`0 sorry`, `0 axiom`, `0 maxRecDepth`)
- **[`Field25519Proofs.lean`](../../../bench/verify/crypto/Field25519Proofs.lean):**
  - **Lines:** 1,577
  - **Public theorems:** 132
  - **Kind:** Reference model (`-- @alien-proof: design-spec`)
  - **What it covers:** `GF(2^255 - 19)` arithmetic, inversion, ladder invariants
- **[`Ed25519Proofs.lean`](../../../bench/verify/crypto/Ed25519Proofs.lean):**
  - **Lines:** 1,031
  - **Public theorems:** 71
  - **Kind:** Reference model (`-- @alien-proof: design-spec`)
  - **What it covers:** Edwards group laws, scalar reduction, canonical signature checks
- **[`Poly1305Proofs.lean`](../../../bench/verify/crypto/Poly1305Proofs.lean):**
  - **Lines:** 1,611
  - **Public theorems:** 75
  - **Kind:** Reference model (`-- @alien-proof: design-spec`)
  - **What it covers:** 5x26-bit limb bounds, carry reduction, final subtraction
- **[`ChaChaGhashAesProofs.lean`](../../../bench/verify/crypto/ChaChaGhashAesProofs.lean):**
  - **Lines:** 2,336
  - **Public theorems:** 196
  - **Kind:** Reference model (`-- @alien-proof: design-spec`)
  - **What it covers:** ChaCha20 quarter-round, counters, GHASH `GF(2^128)`, AES-GCM algebra
- **[`MlKemProofs.lean`](../../../bench/verify/crypto/MlKemProofs.lean):**
  - **Lines:** 3,025
  - **Public theorems:** 123
  - **Kind:** Reference model (`-- @alien-proof: design-spec`)
  - **What it covers:** NTT / INTT, basemul, `Compress_d`, modulus check, FO rejection
- **Total (`AlienPrelude.lean` + `AlienTypedPrelude.lean` + 34 crypto files = 36 files, 1,732 public theorems):**
  - **Audit gate:** `AlienPrelude.lean` (107 theorems) + `AlienTypedPrelude.lean` (339 theorems) + all 34 files in [`bench/verify/crypto/`](../../../bench/verify/crypto/) (1,286 public / 1,808 total theorems) pass `run_verify.aln --verify-acr-file` (`0 sorry`, `0 axiom`, `0 opaque`, `0 native_decide`, `0 macro`, `-DwarningAsError=true`, 100% `#print axioms` audited)

**Public declaration inventory:** 107 shared `AlienPrelude` theorems, 339 shared `AlienTypedPrelude` theorems, 86 generated `AlienNative` typed-to-`AVal` bridge theorems across 11 of the 12 `--typed` crypto extracted modules (`Scalar25519Extracted` emits an empty `AlienNative` namespace, and 107 emitted native definitions across the migrated modules currently require manual conditional bridges -- 4 of which, `SlhDsaExtracted.AlienNative.tree_idx_step_{leaf,next}` and `Asn1DerExtracted.AlienNative.{integer_ok_p,bit_string_ok_p}`, are proved directly in their paired proof files), 603 across 15 extraction-proof files, and 597 across 5 reference-model files imported by extracted proofs (1,732 total; 1,286 crypto public / 1,808 crypto total incl. 522 private helpers; **0** uncoupled crypto debt files). Live semantic mutation (`make verify-crypto-mutants`) exercises 206 semantic-mutation controls across all 14 extracted outputs (204 direct-root controls -- including 11/11 public theorems in `SlhDsaExtractedProof.lean` with separate low-word shift and cross-word carry kills on `tree-idx-step-next`, 5/5 claim-specific kills across all 5 canonical ML-DSA hint-decoding theorems, 3/3 kills on QUIC `sku-can-initiate-phase-ok` phase, ACK, and first-TX-PN floor checks, 9/9 kills across all 3 general-decoder ASN.1 DER roots including 5/5 public semantic DER INTEGER theorems, and 100% root coverage across 11 modules: `Poly1305Extracted` 3/3, `MlKemNttExtracted` 6/6, `Scalar25519Extracted` 3/3, `AesCtExtracted` 6/6, `Field25519Extracted` 9/9 (note: 3 wide-multiplication roots `fp-mul`, `fp-square`, and `fp-a24` use stub replacements to avoid bridge `rfl` recursion-depth abort on call-site operand edits -- still caught on mutation, tracked as bridge-cleanup follow-on), `SlhDsaExtracted` 19/19, `Asn1DerExtracted` 3/3, `QuicKeyUpdateExtracted` 1/1, `P256Extracted` 31/31, `TlsQuicKeyScheduleExtracted` 35/35, and `TlsSansIoExtracted` 37/37 -- + 2 sliced helpers, not exhaustive mutation of all 193 registered roots yet) and reconciles 100% of registered roots (`193`: `189` probed, `4` pending) and production `(export ...)` symbols (`1,659` across `22` source files) against [`crypto_coverage_manifest.txt`](../../../bench/verify/crypto/crypto_coverage_manifest.txt). In `ChaChaGhashExtracted`, `ghash-mul-word` currently binds the concrete `ghash_degree254` theorem; binding a probe to the already-proved universal `ghash_mul_eq_gfmul` theorem is tracked as a follow-on.

**Retired uncoupled reference-model obligation disposition (`MlDsaProofs.lean` + `SlhDsaProofs.lean` + `QuicTlsStateProofs.lean` + `TlsAndAsn1Proofs.lean`, 198 public theorems total; crypto uncoupled debt = 0):**
- **`MlDsaProofs.lean` (17 public theorems retired; 12 superseded by extracted proofs in `MlDsaNttExtractedProof.lean`, 5 retired without extracted successor):**
  - **Superseded by live extraction (`12/17`):** `signed32_mod`, `mont_exact`, `mont_fixnums` -> `signed32_typed_*`, `montgomery_reduce_typed_*`; `power2round_exact` -> `power2_round_typed_spec`; `decompose_exact`, `reciprocal_exact`, `use_make_hint` -> `decompose_typed_spec_*`, `use_hint_make_hint_roundtrip_*`; `sign_mask_word` -> `sign_mask_typed_spec`; `reject_mask` -> `norm_step_typed_spec`, `reject_combine_typed_accept_iff`; `strict_row_exact`, `scan_hints_exact`, `canonical_weight` -> `hint_row_strict_p_iff`, `zero_tail_iff`, `hint_scan_code_accept_iff`, `hint_scan_code_canonical_weight`, `hint_scan_code_endpoint_reject_codes` (with checked typed bridges, totality, `{0,1,2,3}` classification, and 5/5 claim-specific live mutants).
  - **Retired reference-model-only claims (`5/17`, accepted loss of symbolic generality):**
    - `zeta_256` (`1753^256 mod 8380417 = 8380416`): direct executable check `check-zetas` in [`tests/crypto/pqc/pqc_mldsa_test.aln`](../../../tests/crypto/pqc/pqc_mldsa_test.aln) verifies all 256 production twiddle slots against powers of `1753 mod 8380417` (note `layered_roundtrip` checks forward/inverse twiddle pairing and round-trip behavior only, not the constant `1753`).
    - `small_nonfactor`, `q_prime` (primality of FIPS 204 modulus `q = 8380417`): accepted loss of symbolic primality proof; no executable primality test replaces them.
    - `frame_exact` (pure-mode context framing concatenation): direct executable FIPS 204 pure-mode domain-separation and context-length tests in `pqc_mldsa_test.aln`, [`tests/crypto/pqc/acvp_pqc_kat_test.aln`](../../../tests/crypto/pqc/acvp_pqc_kat_test.aln), and OpenSSL 3.5.9 differential parity on x86-64 and AArch64 in [`tests/crypto/openssl_diff/diff_mldsa_openssl.aln`](../../../tests/crypto/openssl_diff/diff_mldsa_openssl.aln).
    - `verify_fields_exact` (boolean verifier accept conjunction): executable signature verification acceptance and hostile-signature rejection tests in `pqc_mldsa_test.aln` and `diff_mldsa_openssl.aln`.
- **`SlhDsaProofs.lean` (20 public theorems retired; 4 superseded by extracted proofs in `SlhDsaExtractedProof.lean`, 16 retired without extracted successor):**
  - **Superseded by live extraction (`4/20`):** `all_12_params_valid`, `all_12_params_bounds` -> `slh_params_fips205_table2_exact`; `treeIdx_step_exact_and_fixnum_safe` -> `tree_idx_step_leaf_sound`, `tree_idx_step_next_sound` (with universal `AlienNative` bridges and separate low-word shift + cross-word carry live mutants); `preHashOk_sound` -> `slh_prehash_ok_fips205_sound` (plus `slh_prehash_bits_exact`, `adrs_tags_exact_and_distinct`, `bswap32_fx_exact_involutive_bridge`, `slhdsa_msg_caps_exact`, and 4-lane CT bit-packers; 11/11 public theorems live-mutant-bound).
  - **Retired reference-model-only claims (`16/20`, accepted loss of symbolic generality):**
    - ADRS / `ADRS^c` byte encoding, length, injectivity, type-domain disjointness, and `setTypeAndClear` trailing zeros (`be32Bytes_inj`, `encodeAdrs_len`, `encodeAdrsC_len`, `encodeAdrs_injective`, `encodeAdrsC_injective`, `adrs_type_domain_disjoint`, `setTypeAndClear_trailing_zeros` -- 7 theorems): direct `setTypeAndClear` and restoration assertions in [`tests/crypto/pqc/slhdsa_test.aln`](../../../tests/crypto/pqc/slhdsa_test.aln); full-layout ADRS encoding and cross-type correctness exercised end-to-end via 18 offline KATs across 7 parameter sets in `slhdsa_test.aln` and OpenSSL 3.5.9 whole-signature differential checks in [`tests/crypto/openssl_diff/diff_slhdsa_openssl.aln`](../../../tests/crypto/openssl_diff/diff_slhdsa_openssl.aln) (7 sets / 204 checks in default `verify-crypto`; all 12 sets / 344 checks via standalone `--full`).
    - `base_2b` big-endian bit-packing, fixnum accumulator safety, and WOTS+ checksum bound (`base2b_msb_first_example`, `base2b_eq_sliceDigitsBE`, `base2b_fixnum_safe`, `wots_checksum_exact` -- 4 theorems): direct `base_2b` boundary vectors in `slhdsa_test.aln`; WOTS+ checksum arithmetic exercised end-to-end through the 18 offline KATs (7 sets) and OpenSSL 3.5.9 differential checks in `diff_slhdsa_openssl.aln` (7 sets / 204 checks by default; 12 sets / 344 checks via standalone `--full`; no standalone WOTS+ checksum unit vector).
    - Iterative TreeHash stack-height invariant, termination, and `<= z + 1` stack bound (`treehash_terminates_single_root`, `treehash_invariant_preserved`, `treehash_stack_bound`, `treehash_feed_stack_bound` -- 4 theorems): Merkle/XMSS/FORS root outputs exercised end-to-end via the 18 offline KATs (7 sets) in `slhdsa_test.aln` and OpenSSL 3.5.9 differential checks in `diff_slhdsa_openssl.aln` (7 sets / 204 checks by default; 12 sets / 344 checks via standalone `--full`); the internal stack-depth bound `<= z + 1` is not directly asserted by tests and is an accepted loss of symbolic proof (bounded structurally in production by static `ParamSet` heights `h' <= 9`, `a <= 14`).
    - Pure vs. pre-hash framing disjointness (`pure_prehash_domain_disjoint` -- 1 theorem): direct two-way pure vs. `HashSLH-DSA` cross-rejection on one parameter/pre-hash pair in `slhdsa_test.aln` (separately, `slhdsa_test.aln` checks the 96-pair `(ParamSet x PreHash)` hash-strength policy matrix, and `diff_slhdsa_openssl.aln` checks pre-framed `message-encoding=0` OpenSSL parity).
- **`QuicTlsStateProofs.lean` (91 public theorems retired; 8 superseded by extracted proofs in `QuicKeyUpdateExtractedProof.lean`, `TlsQuicKeyScheduleExtractedProof.lean`, and `TlsSansIoExtractedProof.lean` -- 6 full + 2 partial -- and 83 retired without extracted successor):**
  - **Superseded by live extraction (`8/91`):** RFC 9001 s6.2 initiation guard (`canInitiate_spec`, `rotate_blocks_reinit` -- 2 theorems, **partial** replacement) -> `quic_sku_can_initiate_phase_ok_iff`, `quic_sku_no_advance_before_ack`, `quic_sku_phase_flip_blocks_reinit`, `quic_sku_can_initiate_aval_iff` in `QuicKeyUpdateExtractedProof.lean` (pure `sku-can-initiate-phase-ok` extracted from `lib/acr_tls_mods/acr_quic_tx.aln` with 3 claim-specific live mutants killing removed phase, ACK, and first-TX-PN floor checks across both typed and raw `AVal` theorems; `sku-rotate-tx!` phase XOR and `SecretSlot` liveness are NOT extracted and are covered by direct `sku-*` unit regressions in `t_w11d_quic_gso_qpack_ku.aln`); TLS 1.3 hash widths & `X25519MLKEM768` group ID (`hashLen_1301`, `hashLen_1302`, `hashLen_1303`, `hashLen_cases`, `hashLen_48_iff`, `group_id` -- 6 theorems) -> `tls_hash_width_48_iff`, `cipher_halg_rfc8446`, `cipher_halg_closed`, `kex_groups_rfc_exact`.
  - **Retired reference-model-only claims (`83/91`, accepted loss of symbolic generality):**
    - QUIC 1-RTT Key Update authentication-before-commit, older-PN handling, phase parity/reachability, `apiKeyUpdate`/`buildPacket` connection wrappers, and per-generation AEAD run budgets (`unprotect_*`, `fail_preserves_keys`, `on1rtt_commit_requires`, `older_pn_*`, `rotate_inv`, `incTx_inv`, `init_inv`, `commit_phase_flip`, `apiKeyUpdate_*`, `build_*`, `closed_*`, `integ_*`, `key_update_keeps_rx_fails`, `run_*`, `reachable_*`, `quic_witness` -- 39 theorems): executable 1-RTT Key Update unit, loopback, and OpenSSL 3.5.9 interop checks (`ku_units=47`: 16 `ku-*` unit checks + 11 `quic-debug-ku` / C1-C3 / M3 / R392 checks + 20 direct production `sku-*` `SecretSlot` unit checks covering `sku-can-initiate`, `sku-rotate-tx!`, `sku-unprotect-1rtt` delayed prev-phase and cleared-prev older-PN rejection, `sku-commit-rx!`, `sku-clear-prev!`, and `sku-wipe!`; plus `ku_live=9` and `openssl_ku=3`) in [`tests/acr/net/quic/t_w11d_quic_gso_qpack_ku.aln`](../../../tests/acr/net/quic/t_w11d_quic_gso_qpack_ku.aln) alongside extracted AEAD limit, replay-window, and counter-preservation theorems in `TlsQuicKeyScheduleExtractedProof.lean`; multi-step connection reachability and per-generation run bounds are accepted symbolic losses.
    - TLS 1.3 dual-hash HKDF schedule widths & PSK ticket suite/binder selection (`hashLen_supported_32`, `suite_digest_width`, `handshake_widths`, `application_widths`, `handshake_cross_hash_distinct`, `psk_*` -- 10 theorems): executable SHA-256/SHA-384 and PSK resumption/binder tests in `tests/acr/net/tls/` and OpenSSL 3.5.9 interop (`tls_sansio_openssl_test.aln`, `t63_acr_tls_aes256_mldsa_pq.aln`); symbolic HKDF/PSK-loop proofs are accepted losses.
    - HelloRetryRequest transcript compression & second-ClientHello retry validation (`u24_length`, `u24_inj`, `messageHash_*`, `append_inj_len`, `frame_inj`, `hrr_*`, `retry_*` -- 16 theorems): live HRR + cookie OpenSSL 3.5.9 interop (`tls_sansio_openssl_test.aln`) plus extracted single-HRR stage guards in `TlsSansIoExtractedProof.lean`; symbolic transcript collision-transfer proofs are accepted losses.
    - `X25519MLKEM768` hybrid share sizes, all-zero X25519 rejection, and combiner injectivity/guessing bounds (`share_sizes`, `server_encaps_*`, `client_decaps_*`, `zero_x25519_rejected`, `x25519Checked_nonzero`, `hybrid_retry_wrong_size`, `combine_*`, `count_le_one_of_inj`, `hybrid_guess_*`, `hybrid_witness` -- 18 theorems): executable hybrid differential and handshake suites (`diff_pqc_openssl.aln`, `t63_acr_tls_aes256_mldsa_pq.aln`, `t64_acr_quic_pq_hw_aead.aln`); abstract combiner guessing bounds are accepted symbolic losses.
- **`TlsAndAsn1Proofs.lean` (70 public theorems retired; 15 superseded by extracted proofs across `Asn1DerExtractedProof.lean`, `TlsQuicKeyScheduleExtractedProof.lean`, and `TlsSansIoExtractedProof.lean`, 55 retired without extracted successor):**
  - **Superseded by live extraction (`15/70`):** general-decoder DER `INTEGER` minimality, rejection of empty / redundant `0x00` / redundant `0xFF`, and full two's-complement canonical uniqueness (`derInt_reject_empty`, `derInt_reject_redundant_zero`, `derInt_reject_redundant_ff`, `derIntVal_nonneg_bounds`, `derIntVal_nonneg_lower`, `derIntVal_neg_bounds`, `derIntVal_neg_upper`, `derInt_canonical_unique` -- 8 theorems) -> `asn1_integer_ok_p_*` in `Asn1DerExtractedProof.lean` (coupled directly to live `lib/asn1.aln` `integer-ok?`, with 5 live mutants binding all 5 public semantic DER INTEGER theorems: `asn1_integer_ok_p_iff`, `rejects_empty`, `rejects_redundant_zero`, `rejects_redundant_sign_ext`, and `canonical_unique`, plus 1 `between?` and 3 `bit-string-ok?` live mutants); big-endian byte-list bounds/injectivity (`beVal_lt`, `beVal_injective_same_len` -- 2 theorems) -> retained inside `Asn1DerExtractedProof.lean` backing `asn1_integer_ok_p_canonical_unique`; TLS/QUIC AEAD limits and QUIC nonce injectivity (`tlsRecordLimit_pos`, `tlsRecordLimit_le_seqMax`, `quicLimits_pos`, `quicConfLimit_le_pnMax`, `quicNonce_injective` -- 5 theorems) -> `tls_record_limit_spec`, `quic_aead_limits_spec`, `quic_pn_nonce_injective`, `aead_limits_exact`, `gcm_limit_strictly_below_rfc8446_bound`.
  - **Retired reference-model-only claims (`55/70`, accepted loss of symbolic generality):**
    - Abstract TLS 1.3 connection/split-handoff state machine, abstract TLS nonce injectivity, & handshake DAG/trust-policy model (`tlsNonce_injective`, `tls_key_nonce_unique`, `pairLt_*`, `tlsInit_inv`, `tlsStep_*`, `tlsSteps_*`, `tls_reachable_*`, `tls_post_handoff_no_step`, `tls_poisoned_permanent`, `tls_limit_fail_closed`, `tlsSplit*`, `tls_split_handoff_*`, `tlsTrust_*`, `tlsHs*` -- 26 theorems) and abstract QUIC multi-space trace & initial-space exclusion model (`quic_initial_excluded_from_security`, `quicInit_inv`, `quicStep_*`, `quicSteps_*`, `quic_reachable_*`, `quic_retransmit_strictly_fresh`, `quic_closed_terminal` -- 7 theorems): executable TLS/QUIC/split-handle/trust-store suites in `tests/acr/net/{tls,quic}/` and `tls_sansio_openssl_test.aln`; abstract trace proofs and `tlsNonce_injective` are accepted symbolic losses.
    - General-decoder DER length canonicality (`beVal_ge_of_head_pos`, `beVal_minimal_injective`, `derLenDecodeU32_*`, `derLen_*` -- 10 theorems): executable strict DER length vectors in [`tests/asn1_test.aln`](../../../tests/asn1_test.aln) and `tests/stdlib/net/x509_hostile_test.aln` (the distinct zero-alloc codec is separately proved in `bench/verify/asn1_checked/Asn1CheckedProof.lean`); general-decoder `read-length` symbolic canonicality is an accepted loss (`read-length` returns 2 values, outside `alien-lean`).
    - Abstract RSA PKCS#1 v1.5 & EMSA-PSS-SHA256 padding models (`ff_run_zero_split_unique`, `pkcs1v15_*`, `zero_run_one_split_unique`, `xorBytes_*`, `pss_*`, `clearTopByte_xor_roundtrip` -- 12 theorems): executable Bleichenbacher / PSS hostile-signature rejection tests in `tests/crypto/adversarial_cve_suite.aln`, `tests/stdlib/net/x509_regress_test.aln`, and OpenSSL differential verification in `diff_webauth_jwks_openssl.aln`; symbolic padding-model proofs are accepted losses.

**NTT scaling and scope**: The shipped inverse transforms return `R * f mod q` after the forward transform, with `R = 2^32` for ML-DSA and `R = 2^16` for ML-KEM. One additional Montgomery reduction recovers `f mod q`. The proofs compose extracted scalar arithmetic over the portable coefficient schedules and bound the intermediate arithmetic. They do not extract the `i64-vec-ntt` builtin, vector mutation, offsets, or architecture-specific leaves.

**Remaining extraction gaps**: P-256 point arithmetic and safegcd are not proved. ChaCha20 block I/O and live round scheduling are not extracted. TLS/QUIC extraction covers suite, guard, and RFC 9001 s6.2 `sku-can-initiate-phase-ok` logic plus selected counter transitions, not HKDF, TLS nonce construction, authenticated QUIC Key Update commit, or socket-owner CAS. General ASN.1 extraction covers `between?`, `integer-ok?`, and `bit-string-ok?`, not 2-value `read-length` or recursive TLV decoding. Mask theorems establish which values the masks select or reject, not timing guarantees.

**No Lean coverage**: SHA-2, HMAC, HKDF, PBKDF2, SHA-3, HPKE composition, RSA arithmetic and PKCS#1/PSS padding, general-decoder DER length (`read-length`), X.509 path validation, JWKS policy, CSPRNG, zeroization, and the TLS / QUIC handshake state machines -- including PSK/binder selection, HRR transcript binding, hybrid combiner & zero-share handling, and Key Update commit / `sku-rotate-tx!` -- beyond the extracted guards (`suite/hash-width/group constants`, record and AEAD limits, replay window, single-HRR stage guard, QUIC packet-number nonce injectivity, and RFC 9001 s6.2 `sku-can-initiate-phase-ok`) and `QuicH2Safety` in `bench/verify/acr/`.

## 5. Constant-Time Evidence & Its Limits

Five independent kinds of evidence exist, and none of them alone is a CT proof of the shipped binary:

1. **Construction**: masked selects, fixed iteration counts, no secret-indexed tables, no secret division or variable shifts, verify-before-decrypt.
2. **`alien-ir-verify --ct-check`**: two-level taint analysis over compiler dumps. The dumps come from a separate compile of the source at `-O1` and `-O2`: they are closely related to the shipped code, but not identical to it, and `-Os` code is not dumped. Level A runs on AIR-L; Level B runs on post-RA MIR for **both** x86-64 ([`xa_irv_ct.aln`](../../../tools/ir_verify/xa_irv_ct.aln)) and AArch64 ([`xa_irv_ct_a64.aln`](../../../tools/ir_verify/xa_irv_ct_a64.aln)). It rejects secret branches, secret memory addresses, secret division and variable shifts, secret allocation lengths, unaudited runtime calls and unmodeled opcodes. It does not check [input ranges](../../cryptography.md#3-known-side-channel-gaps-explicitly-tracked--actively-being-closed). Functions that pass on both targets at `-O1` and `-O2`: `bytes-ct-eq`, `ct-diff-mask`, `ct-select-bytes` (the ML-KEM FO compare and masked select), the Ed25519 scalar functions and native comb caller, the native X25519 ladder caller, the pure-Alien ChaCha20 quarter round and block, the Poly1305 clamp, limb update, full-block loop, freeze and finish, the GHASH `GF(2^128)` multiply, ML-KEM reductions and NTT/INTT, ML-DSA reductions, hints, NTT, `decompose-ct`, the combined reject mask and the oblivious `ExpandS` / `SampleInBall` compactions, SHA3-256/512 and SHAKE128 callers, full bitsliced AES-128 / AES-256 encryption and key schedule, and the P-256 field and scalar arithmetic, safegcd inversions and comb scalar multiplication, plus the struct-field code: the Ed25519 `Field` arithmetic and RFC 8032 point formulas over a test-only `EdPoint` probe, the ML-KEM decapsulation core over `DecapsKey` and ML-DSA signing kernels over `SignState`. Heap regions are field-sensitive: every exact aligned word of a fresh allocation (and of a struct parameter declared with a field list such as `0[[3SVVS]ns]`) keeps its own abstract value, and any other write collapses the object to region-wide taint. No pinned finding remains; the only expected failures are negative audits (`i64-vec-ntt` with a secret offset or length, a secret `bytes-keccak-xof4x` length or `i64-vec-pqmul` spec) and mutated copies of audited functions with one injected secret branch, index or allocation. Details: [CRYPTOGRAPHY.md, `--ct-check`](../../cryptography.md#constant-time-taint-verification---ct-check).
3. **`alien-ir-verify --ct-leaf`**: a machine-code auditor ([`xa_irv_ct_leaf.aln`](../../../tools/ir_verify/xa_irv_ct_leaf.aln), [`xa_irv_ct_leaf_a64.aln`](../../../tools/ir_verify/xa_irv_ct_leaf_a64.aln)) for the hand-emitted leaves that never pass through MIR. It reads machine code of named functions: the leaf symbols of a `-g` ELF executable or object, or raw bytes given as hex. It decodes them with a pure Alien x86-64 (legacy, SSE, VEX, the EVEX rotate group) and AArch64 decoder and runs a taint fixpoint over every path: every instruction must decode to a modeled form (unknown opcodes, literal pools, unreachable non-padding bytes, indirect branches and divides fail; hardware leaves may not call anything, while C-ABI shims and their trampoline helpers may call only the functions modeled for their kind), conditional branches and load/store bases and indices must be public (stack offsets and bounded public counters are tracked exactly), and at every `ret` no xmm/ymm half, `v0..v31` register, AArch64 `x30` link register or frame cell may hold secret data. Contents of every argument pointer (keys, plaintext, state, tables) are secret; only context-struct fields, lengths, counters and probe inputs are public. Each leaf declares how many verdict branches it may take on any execution path (on x86-64 a `je` or `jne` directly after a 64-bit `or r1, r2` of two different registers, or after `ptest x, x` or `vptest x, x`; on AArch64 a `cbz` or `cbnz` directly after an unshifted 64-bit `orr` of two different registers, neither of them the zero register `xzr`, and the `cbz` or `cbnz` must test all 64 bits of the register that the `orr` wrote; on both, no other edge may enter the branch past the `or`, `orr` or test): the AEAD opens 1, the AVX2 NTT 4 and the AVX2 NTT-domain product 2. The NTT and product branches are input range gates, whose instructions and bounds are checked, not whether inputs stay within them. AEAD opens fall into two groups. **Decided by shape** (x86-64 `rt_aead_aes128_gcm_hw`, `rt_aead_aes256_gcm_hw`, `rt_aead_chacha20_avx2`, `rt_aead_chacha20_avx512`): the declared number is an upper bound. The audit checks only the shape above, not what the registers hold, so it does not show that the branch tests the tag. **Pinned** (x86-64 `rt_aead_aes128_gcm_fast_hw`, `rt_aead_aes256_gcm_fast_hw`, `rt_aead_aes256_gcm_siv_hw`; AArch64 `rt_aead_aes128_gcm_hw`, `rt_aead_aes256_gcm_hw` and ChaCha20-Poly1305 under the symbol `rt_aead_chacha20_avx2`): the leaf must have exactly 1 such branch, and its machine code must match a reviewed SHA-256 in [`xa_irv_ct_leaf_pin.aln`](../../../tools/ir_verify/xa_irv_ct_leaf_pin.aln). That SHA-256 covers the machine code of that one leaf, not its callers, other leaves or the rest of the binary, and it says nothing about timing. The x86-64 ECC arithmetic leaves additionally require clean GPRs and flags and have no verdict branches. This does not audit the ECC VM interpreter, its masked table scan, or its portable AArch64 arithmetic: the caller CT checks trust the VM summary, and portable arithmetic is tested by differential parity. For other leaves, residual secrets in general-purpose registers are out of scope except AArch64 `x30`. Per-instruction latency other than forbidden divides and secret-operand bit scans is also out of scope. Details: [CRYPTOGRAPHY.md, `--ct-leaf`](../../cryptography.md#machine-code-leaf-audit---ct-leaf).
4. **Execution traces** ([`ct_trace_test.aln`](../../../tests/crypto/constant_time/ct_trace_test.aln)): runs the AArch64 machine code of 31 named library operations under `qemu-aarch64`. Each must execute the same blocks for five variants, at `-O2`, at `-O2` without hardware leaves, and at `-Os` (**93** checks); one PEM operation (`pem-tail`) varies only the public length after the key. Nine must also use the same load and store addresses and divide operands for two secrets at `-O2` (**9** checks). ML-KEM decapsulation runs as a whole, with its re-encryption. ML-DSA-44 signing is compared only up to the last block of `crypto_mldsa/hints` in the run that gets there first: the accept decision and packing after it, and later attempts of the longer run, are not compared, and the runs differ in message and randomness, not in the key. The suite total of **110** adds two decoder runs with a lowered output limit, one sanity check, four controls that must be caught and one damaged-trace check. A pass is evidence for the secrets that ran, not a proof.
5. **`dudect`**: Welch t-tests on native timings. Informational only; only the intentional non-CT positive control gates CI.

**Not covered by a static constant-time check as a whole**: the ML-KEM re-encryption inside decapsulation (selected coefficient kernels are checked on their own, and whole decapsulation by execution traces) and the ML-DSA rejection-loop driver (variadic string concatenation and loop-precision limits of the verifier, not struct fields), the Poly1305 / ChaCha20-Poly1305 wrappers (tail padding via concatenation) and `wasm32` code generation.

## 6. Reproducible Verification

Prerequisites (checked and installable with `./tools/scripts/setup-deps.sh --check` / `./tools/scripts/setup-deps.sh`): a POSIX shell with coreutils, `make`, Lean 4.36.0 (`lean` on `PATH` or in `$HOME/.local/bin`), OpenSSL 3.5+ with ML-KEM / ML-DSA, `/usr/bin/python3` (OpenSSL oracle drivers only), and `qemu-aarch64` for AArch64 runs on x86-64 hosts. A one-time cold bootstrap needs a C11 compiler.

```bash
# Build the self-hosted toolchain (checks the Stage-2 == Stage-3 fixed point)
make

# The full 8-step cryptography gate; strict mode turns every [SKIP] into a failure
VERIFY_CRYPTO_STRICT=1 make verify-crypto
# expected: 0 failed, proofs: 36 file(s) / 1732 theorem(s), 0 distinct skip(s), and VERIFY_CRYPTO_OK

# Lean 4 proofs (run in parallel via sh/run-parallel; VERIFY_JOBS controls concurrency) and drift checks only
make verify-crypto-lean

# One proof file through the same static gate
./bench/verify/run_verify.aln --verify-acr-file bench/verify/crypto/Scalar25519ExtractedProof.lean

# Constant-time taint check of a single function (x86-64, then AArch64 Level B)
build/alien-ir-verify --file prog.aln --ct-check ed-reduce64-ct:0s
build/alien-ir-verify --arch aarch64 --file prog.aln --ct-check ed-reduce64-ct:0s

# Machine-code audit of every hand-emitted crypto leaf linked into a -g binary (either ISA)
build/alien --file prog.aln --bin prog -g && build/alien-ir-verify --ct-leaf prog

# Classical + PQC benchmark versus OpenSSL and Go (digest parity is checked before timing)
mkdir -p /tmp/crypto-bench && ./bench/crypto/run.aln /tmp/crypto-bench 7 5
```

Gate steps (implemented in [`tests/crypto/run_verify_crypto.aln`](../../../tests/crypto/run_verify_crypto.aln)):
- (1) `bench/verify/AlienPrelude.lean` + `bench/verify/AlienTypedPrelude.lean` + all 34 required crypto Lean files verified in parallel via `sh/run-parallel` (36 files, 1,732 public theorems; 1,286 crypto public) + 10 hand-edit rejections + 11 extraction drift checks + 206 live semantic-mutation controls across all 14 outputs with 193-root / 1,659-export coverage manifest reconciliation.
- (2) `tests/run_pkg_test.aln crypto` (20 standalone pure-module compiles, functional/Wycheproof/ACVP/P-256/SLH-DSA/SHA/BLAKE2b/SHA-1/streaming-CBC/XEdDSA/BLAKE3 suites) and `tests/run_pkg_test.aln cryptoproto` (4 pure-module compiles + 326 Noise/age/Argon2/Bech32 checks incl. all 6 Noise AESGCM OpenSSL-pinned suites + 8,000 hostile inputs across `-O1`/`-O2`/GC64K/AArch64).
- (3) Hostile-input CVE red-team suite (`adversarial_cve_suite.aln`), bitsliced AES, CSPRNG/`SecretBuf`, live `/proc/self/mem` `SecretSlot` zero-residue (`secret_slot_residue_test.aln`), HW AEAD v2 (`hw_aead_v2_driver.aln`), AArch64 SIMD parity (`a64_simd_crypto_test.aln`), ML-DSA X.509, live OpenSSL 3.5.9 `libssl` TLS 1.3 sans-I/O interop (`tls_sansio_openssl_test.aln`), multi-threaded `SecretSlot` + `--lib` regression (`secret_slot_mt_lib_test.aln`), WebAssembly crypto parity (`wasm32_crypto_test.aln`), user CT ergonomics (`user_ct_ergonomics_test.aln`), and `crypto_safe` static misuse rejection + GCM-SIV CT audit.
- (4) `dudect` positive control; (5) 11 required Pure-Alien OpenSSL / reference-oracle differential drivers (`diff_aes_gcm_any_iv_openssl.aln`, `diff_crypto_stream_openssl.aln`, `diff_crypto_xeddsa_blake3.aln`, `diff_gcm_siv_openssl.aln`, `diff_hpke_xwing.aln`, `diff_mldsa_openssl.aln`, `diff_noise_pq_openssl.aln`, `diff_openssl_fuzz.aln`, `diff_pqc_openssl.aln`, `diff_slhdsa_openssl.aln`, `diff_webauth_jwks_openssl.aln`).
- (6) CT-taint suite (`4,232` checks + `20` SLH-DSA checks) and machine-code leaf + C-ABI shim audit (`1,010` suite checks: `671` ELF/object/negative + `1` JIT fuel + `338` synthetic `--ct-leaf-hex`; the 123 leaf-audit unit tests run in `alien-ir-verify --selftest`); (7) post-quantum ACR TLS / QUIC suites on x86-64 and AArch64; (8) repository-wide static crypto footgun audit, 39 pure `--caps none` module checks, and Web Live import-size budget (`62,920 <= 819,200 B`).

### WebAssembly functional parity

Run `build/alien-run tests/crypto/wasm32_crypto_test.aln` from the repository root. The standalone suite compiles the same deterministic driver with `--caps none --strict-types --shake` for x86-64 Linux, `wasm32-web` and `wasm32-wasi`. It checks all 256 bits of 13 SHA-256 vectors and 26 SHA-256 fingerprints of cryptographic output transcripts (including OpenSSL-pinned `noise-aesgcm` with 32-bit counter carry, streaming CBC/EtM, Signal XEdDSA, BLAKE3 with bounded chunked XOF reads and 32-bit carry seek, SLH-DSA-SHA2-128s, Argon2id/Argon2i with PHC, Bech32/Bech32m, and X.509 CRL), with separate assertions for successful verification, opening and rejection. It also checks minimal Wasm name-section tree shaking and enforced default-build byte budgets for `crypto_sha256` (`114,688 B` budget; measured `25,263`/`25,497 B`), `field25519` (`153,600 B` budget; measured `74,741`/`74,979 B`), HS256-only `webauth_hs256` (`245,760 B` budget; measured `202,020`/`202,271 B`, zero PQC/Argon2/Bech32/Ed25519/SHA-512/ECC symbols), and `full_crypto_driver` (`1,572,864 B` budget; measured `1,398,858`/`1,399,189 B` for `wasm32-web`/`wasm32-wasi`). Node and Bun are optional hosts; a missing engine is reported as `[SKIP]`, not a pass. See the [test README](../../../tests/crypto/README.md#webassembly-crypto-parity) for coverage and limits.

## 7. Threat Model

**Assets**: long-term private keys (Ed25519, P-256, ML-DSA, ML-KEM seeds, X25519), TLS / QUIC traffic and resumption secrets, session tickets, password hashes, and the integrity of verified signatures and certificate chains.

**Adversaries in scope**:

- **Active network attacker** (on-path, can inject, drop, replay, reorder and modify TLS 1.3 / QUIC traffic, and run malicious servers or clients): downgrade, key-share and HelloRetryRequest manipulation, PSK binder and ticket confusion, record-limit and sequence wrap, KeyUpdate, Finished and CertificateVerify forgery, transcript confusion between SHA-256 and SHA-384 suites.
- **Malicious input supplier**: hostile DER / PEM / X.509 / JWKS / SSH key / ciphertext / signature encodings aimed at memory exhaustion, parser confusion, signature malleability, algorithm confusion (`alg=none`, `HS*` vs `kty=oct`), low-order points, invalid ML-KEM keys and Bleichenbacher-style oracles.
- **Remote and same-host timing attacker** able to time operations on secrets (no physical access): secret-dependent branches, memory addresses, variable-latency instructions, early-exit comparisons.
- **Post-compromise memory disclosure** (core dumps, forked children, freed pages) against key material.

**Out of the model**: physical side channels (power, EM, acoustic), fault injection and Rowhammer, speculative-execution attacks beyond avoiding secret-dependent branches and addresses, a compromised OS kernel or hypervisor, and a malicious compiler binary (the compiler is in the TCB; its fixed point and differential tests are the mitigation).

## 8. Out of Scope & Known Boundaries

- **No external audit yet; no FIPS / CC validation.** This package exists to start one.
- **Hand-emitted machine-code leaves** (AEAD, SHA and PQC on both ISAs) are outside MIR CT-taint; `alien-ir-verify --ct-leaf` audits their machine code under the model in [Section 5](#5-constant-time-evidence--its-limits) (all pointed-to data secret, declared verdict branches, no general-purpose register residue check), and they are tested differentially and by `dudect`.
- **Lean reference models** (597 public theorems in 5 files imported by extracted proofs; all 4 uncoupled crypto reference models `MlDsaProofs`, `SlhDsaProofs`, `QuicTlsStateProofs`, and `TlsAndAsn1Proofs` were retired in Wave B with obligation-by-obligation extracted-successor and executable-test mapping in [Section 4](#4-lean-4-proof-inventory-extraction-vs-reference-model)) are mathematical specifications imported by extracted proofs rather than direct extractions themselves.
- **Extraction semantics**: `alien-lean` models the source language (61-bit fixnum wrapping, Alien value model), not the compiled code; the extractor and the compiler are both trusted.
- **`wasm32`** has sampled functional parity coverage under Node and Bun only. No browser, standalone WASI runtime, constant-time analysis, or JIT timing test is included.
- **Garbage-collected `str` values vs `SecretSlot` / `SecretBuf`**: Live traffic keys in `lib/crypto_safe.aln` (`Aead256SlotKey`, `GcmSiv256SlotKey`, `AeadStream`/`AeadOpenStream`), TLS 1.3 (`lib/acr_tls_mods/acr_tls_pqc.aln`, `lib/acr_tls_mods/acr_tls.aln` with lane-scoped duplex slot ownership and abort/EOF wipes), gRPC-TLS (`lib/acr_tls_mods/acr_grpc_tls.aln`), and QUIC (`lib/acr_tls_mods/acr_quic_crypto.aln`) are stored in non-moving `SecretSlot` slabs (`MADV_DONTDUMP` + `MADV_WIPEONFORK`, DSE-immune `store-rel + fence` wipe, verified by `/proc/self/mem` in `tests/crypto/secret_slot_residue_test.aln`), eliminating live traffic-key GC residue. Handshake ephemeral scalars/transcripts and non-slot `str` callers still pass through the GC heap until vaulted (`SecretBuf`/`SecretSlot`), and only `secret-new-locked` / `secret-lock!` buffers are `mlock`ed (best effort).
- **Adversarial vectors** are generated locally in the Wycheproof and ACVP test-group taxonomy and pinned against OpenSSL 3.5.9; they are not an import of the upstream Wycheproof JSON corpus and not an ACVP certificate. Strict high-level `crypto` and 12-byte AES-GCM entrypoints reject non-96-bit IVs by policy; explicit `bytes-aes{128,256}-gcm-{seal,open}-iv` builtins support NIST SP 800-38D Section 7.1 arbitrary-length IVs (`1..2^28` B) when needed for protocol interoperability (`diff_aes_gcm_any_iv_openssl.aln`).
- **Protocol scope**: TLS 1.3 only (no TLS 1.2, no 0-RTT); composite certificates are not negotiated; QUIC is a subset implementation (and `quic-client-config ""` with an empty pin performs certificate-key proof-of-possession without X.509 CA/hostname verification; callers requiring server authentication must supply a non-empty SPKI pin).
- **Performance** (see [`bench/crypto/README.md`](../../../bench/crypto/README.md), [`bench/crypto/results.json`](../../../bench/crypto/results.json), and [`bench/crypto/tls_results.json`](../../../bench/crypto/tls_results.json)) is not an audit target: on pinned AMD EPYC Genoa x86-64 core 91 (1 thread/core, 11 interleaved rounds, Go built with `GOFIPS140=off`), Alien is **faster than OpenSSL 3.5.9 on 10/11 compared workloads (`1.04x-3.50x`) and faster than Go 1.27.3 on 10/11 (`1.18x-3.97x`), with SHA-NI hardware-floor parity on `sha256_64k`** (`1,449` MB/s Alien vs `1,451` OpenSSL and `1,448` Go, `1.00x`), and leads OpenSSL 3.5.9 on all 11/11 TLS 1.3 SansIO / QUIC 1-RTT / Noise AESGCM workloads (`1.05x-2.32x`, pinned core 91, steady-state setup outside timing on both arms, OpenSSL swapping two plaintext buffer pointers instead of copying the plaintext and Alien feeding `sansio-open-app` plaintext directly into the next iteration; handshake rows pair Alien's production SansIO client against a minimal bench server responder executing all server crypto, cookie-only stateless HMAC-SHA256 HRR, and strict RFC 8446 mTLS Certificate/CertificateVerify/Finished validation with empty per-entry extensions, without generic ClientHello negotiation). The four handshake ratios compare different amounts of work, because OpenSSL runs its full server and Alien a minimal one; a client-only measurement follows. In the TLS record rows OpenSSL copied each record twice in its transport and Alien not at all, which favors Alien; the corrected runner copies once on both sides. In a separate pinned head-to-head measurement (outside `results.json`), 16 KiB RFC 8452 AES-256-GCM-SIV runs at `7,743 MB/s` (`22.6x` OpenSSL 3.5.9).

## 9. Priority Audit Focus Checklist

Ordered by estimated risk times exposure. Each item names the files to start from.

1. **Hand-emitted AEAD, SHA-512 and PQC leaves**: 8-block VAES + VPCLMULQDQ and 4-block AES-NI + PCLMULQDQ GCM, the fused AVX2 / AVX-512VL ChaCha20-Poly1305 leaf, the BMI2 + AVX SHA-512 leaf, and the scalar and AVX2 4-lane Keccak-f[1600], AVX2 ML-DSA / ML-KEM NTT and NTT-domain product leaves with their exact-range gates ([`src/xa_comp_aead_x64.aln`](../../../src/xa_comp_aead_x64.aln)), stitched AESE / PMULL, fused NEON ChaCha20-Poly1305, SHA512H, SHA3 Keccak and NEON polynomial leaves ([`src/comp/xa_comp_aead_a64.aln`](../../../src/comp/xa_comp_aead_a64.aln)): constant-time behavior, the one-pass ChaCha20-Poly1305 opens on both targets and x86-64 GCM opens (decrypt, constant-time tag compare, output wipe on mismatch), counter and length overflow, tail handling, frame and register wiping, CPUID / OSXSAVE / XCR0 / `AT_HWCAP` dispatch and the `ALIEN_NO_HW_AEAD=1|2` / `ALIEN_NO_HW_SHA=1` / `ALIEN_NO_HW_PQC=1` fallbacks ([`src/air/rt/xa_air_rt_w1_data_aead.aln`](../../../src/air/rt/xa_air_rt_w1_data_aead.aln)). Branch, address and register / frame-wipe invariants of the emitted bytes are machine-checked by `alien-ir-verify --ct-leaf`; review its leaf policy table and verdict-branch declassification ([`tools/ir_verify/xa_irv_ct_leaf.aln`](../../../tools/ir_verify/xa_irv_ct_leaf.aln)).
2. **P-256 signing and key derivation**: the precomputed comb tables and their exception-freedom argument, complete formulas, safegcd inversions, Montgomery scalar arithmetic and RFC 6979 nonce generation in [`lib/secret_mods/crypto_p256.aln`](../../../lib/secret_mods/crypto_p256.aln), and the delegation from [`lib/acr_tls_mods/acr_tls_crypto.aln`](../../../lib/acr_tls_mods/acr_tls_crypto.aln) (5-limb results and extra arguments travel through the GC-scanned thread-context value slots, which the CT verifier models).
3. **ML-KEM decapsulation and hybrids**: FO implicit rejection, 7.2 modulus check, `X25519MLKEM768` combiner and zero-share handling in TLS ([`lib/acr_tls_mods/acr_tls_pqc.aln`](../../../lib/acr_tls_mods/acr_tls_pqc.aln)) and QUIC ([`lib/acr_tls_mods/acr_quic_crypto.aln`](../../../lib/acr_tls_mods/acr_quic_crypto.aln)).
4. **ML-DSA signing side channels**: rejection loop, oblivious `ExpandS` / `SampleInBall` compaction, hint generation and the allocation-free `decompose-ct` ([`lib/crypto_mldsa.aln`](../../../lib/crypto_mldsa.aln), [`lib/crypto_mldsa_ntt.aln`](../../../lib/crypto_mldsa_ntt.aln)).
5. **TLS 1.3 state machine**: key schedule (SHA-256 and SHA-384), HelloRetryRequest, PSK binders and ticket cipher binding, KeyUpdate, record budgets, single-owner epochs, ML-DSA CertificateVerify, certificate path validation, SAN / NameConstraints ([`lib/acr_tls_mods/acr_tls.aln`](../../../lib/acr_tls_mods/acr_tls.aln), [`lib/acr_tls_mods/acr_tls_msg.aln`](../../../lib/acr_tls_mods/acr_tls_msg.aln), [`lib/acr_tls_mods/acr_tls_psk.aln`](../../../lib/acr_tls_mods/acr_tls_psk.aln), [`lib/acr_tls_mods/acr_tls_asn1.aln`](../../../lib/acr_tls_mods/acr_tls_asn1.aln)).
6. **QUIC packet protection**: header protection, packet number recovery, key update, Initial secrets and CRYPTO reassembly limits ([`lib/acr_tls_mods/acr_quic.aln`](../../../lib/acr_tls_mods/acr_quic.aln), [`lib/acr_tls_mods/acr_quic_wire.aln`](../../../lib/acr_tls_mods/acr_quic_wire.aln)).
7. **Parsers on hostile input**: DER / X.509 / PEM / SSH / JWKS bounds and canonicality, RSA verify padding checks, ML-DSA AlgorithmIdentifier strictness ([`lib/asn1.aln`](../../../lib/asn1.aln), [`lib/pki_mods/x509*.aln`](../../../lib/pki_mods/x509.aln), [`lib/secret_mods/webauth_jwks.aln`](../../../lib/secret_mods/webauth_jwks.aln)).
8. **Assurance-tool soundness**: false-PASS risks in the CT-taint verifier ([`tools/ir_verify/`](../../../tools/ir_verify/)) and semantic gaps between the `alien-lean` value model and the runtime ([`tools/lean/`](../../../tools/lean/), [`bench/verify/run_verify.aln`](../../../bench/verify/run_verify.aln)).
9. **Key lifecycle**: `SecretBuf` allocation, wipe and unmap, `rt_ffi_zeroize` surviving optimization, and residual GC copies ([`lib/secret_mods/crypto_secret.aln`](../../../lib/secret_mods/crypto_secret.aln), [`src/air/rt/xa_air_rt_pal_ffi.aln`](../../../src/air/rt/xa_air_rt_pal_ffi.aln)); CSPRNG plumbing ([`src/xa_air_rt_w1_sys.aln`](../../../src/xa_air_rt_w1_sys.aln)).
10. **CT paths without a static check of the whole path**:
    - ML-KEM re-encryption inside decapsulation: selected coefficient kernels pass CT-taint on their own, but the `cbd-vec` loop that expands and samples the noise is not checked separately. The decapsulation traces of `ct_trace_test.aln` run it as part of the whole operation, for the secrets that ran and on AArch64 only.
    - The ML-DSA rejection-loop driver: traced for ML-DSA-44 signing only, up to the last block of `crypto_mldsa/hints` in the run that gets there first.
    - The Poly1305 / ChaCha20-Poly1305 library wrappers (tail padding via concatenation), HPKE compositions and Argon2: traces cover a ChaCha20-Poly1305 seal and Argon2i, not HPKE contexts.
    - The portable runtime fallbacks: [`rt_ct_taint_test.aln`](../../../tests/crypto/constant_time/rt_ct_taint_test.aln) lists the routines it checks, some of which pass only at Level A.
    - No constant-time check at all: `wasm32` code generation. General-purpose register residue at return is checked for only some leaves.

    (The X25519 ladder, Ed25519 comb scan and struct point formulas, the ML-KEM decapsulation core over `DecapsKey`, the ML-DSA kernels over `SignState`, pure-Alien ChaCha20 / Poly1305 / GHASH and the P-256 core now pass CT-taint on both targets; the hand-emitted leaves are covered by `--ct-leaf`.)

## 10. Internal Red-Team Pass (v3.0)

Before publishing v3.0, the maintainers ran a mock external audit across every item of [Section 9](#9-priority-audit-focus-checklist), closed the remaining Lean extraction gaps (P-256 general Montgomery mul/sq, ML-KEM/ML-DSA full NTT round-trips, universal 128-bit GHASH Karatsuba equivalence, and direct TLS/QUIC guard extraction), added field-sensitive struct CT-taint and user-facing `--ct-check-all` diagnostics, added the hostile-input CVE red-team fuzzer (`adversarial_cve_suite.aln`, fixing IP-literal hostname handling in `lib/pki_mods/x509_ext.aln` and negative timestamps in `lib/pki_mods/x509_verify.aln`) and the repo-wide static crypto footgun linter (`crypto_footgun_audit.aln`), and re-verified all 73 strict checks. This is internal review by the project, **not** an independent third-party audit, and it does not replace one.

1. **Hand-emitted leaves.**
   - Checked: the `--ct-leaf` policy table ([`xa_irv_ct_leaf.aln`](../../../tools/ir_verify/xa_irv_ct_leaf.aln), `xcl-policy`) names every leaf symbol emitted by `src/xa_comp_aead_{x64,a64}.aln` plus the SHA-NI / SHA-2 leaf. Each AEAD open may have one verdict branch: an upper bound for leaves decided by shape, an exact count for leaves pinned by SHA-256. The x86-64 NTT and NTT-domain product leaves have four and two input range gates. The AArch64 polynomial leaves have no verdict branches.
   - Checked: `ALIEN_NO_HW_AEAD`, `ALIEN_NO_HW_SHA` and `ALIEN_NO_HW_PQC` are honored by the runtime and by both kits.
   - Fixed: the SHA-256, SHA-512 and AES-GCM rows of [Section 3](#3-primitive-inventory) still said "Not audited" after `--ct-leaf` landed.
   - Residual: general-purpose register residue at return is not checked.
2. **P-256.**
   - Checked: RFC 6979 `bits2octets` reduces the digest mod `n` before the HMAC-DRBG. The candidate loop is bounded at 64 tries and releases only an accept bit. `sign-finish` rejects `r = 0` or `s = 0` with a masked zero test and draws the next candidate. Verification range-checks `r` and `s` before it decodes the point. Uncompressed and compressed SEC1 coordinates are range-checked before the curve check.
   - Residual (cosmetic): the error strings keep the `x509_crypto:` prefix from before the split into `crypto_p256`.
3. **ML-KEM hybrids.**
   - Checked: QUIC (`quic-srv-kex` / `quic-cli-kex`) and TLS (`tls-shared-secret`) reject all-zero X25519 outputs with full-length constant-time compares, and the QUIC hybrid also requires a non-zero ML-KEM half. Share sizes are exact (1216 / 1120 / 32 bytes). A tampered ML-KEM ciphertext yields the FIPS 203 implicit-rejection secret, which then fails Finished.
   - Documented: QUIC derives the hybrid ML-KEM seed and X25519 scalar from one CSPRNG X25519 scalar with HKDF under distinct labels.
4. **ML-DSA signing.** Checked: the reductions, hints, `decompose-ct`, combined reject mask and both oblivious compactions pass CT-taint on both targets, and the ACVP-style suite covers 0 / 4 / 255 / 256-byte contexts. The high-part extraction, hints and reject mask also pass over a field-sensitive `SignState`. Residual: the rejection-loop driver itself is outside the verifier.
5. **TLS 1.3 state machine.**
   - Fixed: the TLS SHA-384 schedule now uses the hardware-dispatched `bytes-sha384` builtin, so the caveat that it used the portable core was stale and is removed.
   - Historical v3.0 note: `QuicTlsStateProofs` originally modeled dual-hash widths, PSK suite binding, HRR transcript binding, and hybrid share rules as a hand-written reference model; it was retired in Wave B after coupling RFC 9001 s6.2 `sku-can-initiate-phase-ok` into `QuicKeyUpdateExtractedProof` (see [Section 4](#4-lean-4-proof-inventory-extraction-vs-reference-model)).
6. **QUIC packet protection.**
   - Checked: reserved header bits are rejected after header protection is removed, and Key Update commits only after next-phase authentication (exercised in `t_w11d_quic_gso_qpack_ku.aln`, with `sku-can-initiate-phase-ok` extracted in `QuicKeyUpdateExtractedProof`).
   - Checked: QUIC reaches TLS parity for `TLS_AES_256_GCM_SHA384` and ML-DSA-44/65/87 in `t64` on x86-64 and AArch64.
7. **Hostile parsers.** Checked: the Wycheproof-derived corpus (946 assertions) and the ACVP-style PQC suite (340) pass at `-O1`, `-O2`, GC64K and AArch64. These are local generations in the upstream taxonomy, not the upstream JSON files.
8. **Assurance-tool soundness.**
   - Fixed: all 9 extracted bridge modules (`Field25519`, `Scalar25519`, `MlKemNtt`, `MlDsaNtt`, `P256`, `AesCt`, `Poly1305`, `ChaChaGhash`, and `TlsQuicKeySchedule`), the shared `AlienPrelude`, and their proof files are required files, verified in parallel with 6 live extraction drift checks and 5 negative hand-edit rejections; deleting or hand-editing any bridge fails the gate.
   - Checked: `diff_hpke_xwing.aln` and `diff_gcm_siv_openssl.aln` are part of the 11 required differential drivers.
9. **Key lifecycle.**
   - Fixed: the CSPRNG source audit in `csprng_secret_test.aln` read `rt_pal_getrandom` from [`src/air/rt/xa_air_rt_pal.aln`](../../../src/air/rt/xa_air_rt_pal.aln) after the routine moved to `src/xa_air_rt_pal_lib.aln`, so the strict gate failed (1 of 132 checks). The test now reads the new file and passes 132/132.
   - Documented: `SecretBuf` vaults cover TLS ticket keys, tickets, handshake seeds and QUIC 1-RTT secrets, but live connection secrets are GC strings that are dropped, not wiped.
10. **CT paths without a static check of the whole path.** Fixed: the list was stale (it still named the X25519 ladder, the Ed25519 comb scan and pure-Alien ChaCha20 / Poly1305 / GHASH, all now CT-taint audited). It is rewritten in [Section 9](#9-priority-audit-focus-checklist) to name only what remains.
