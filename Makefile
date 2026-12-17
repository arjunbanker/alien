# (\ /) Alien -- Agent Language: Immutable, Effect-safe, Native
# Day-to-day toolchain (compile, link, test, fmt, render, eval, native verifier, script runner): zero gcc, zero as/ld,
# zero libc, zero Python. Two stated exceptions: the one-time cold `make bootstrap` needs a C11 compiler + libm, and
# `make verify` needs lean (it fails closed without it; zero python3).

CC ?= cc
COMPILER ?= build/alien-compiler
# Host detection: Linux x86-64 is the default build; a macOS Apple Silicon host (Darwin + arm64) builds native arm64
# Mach-O executables instead (the `ifdef DARWIN_HOST` recipes below; docs/MULTI-TARGET.md#native-macos-apple-silicon-host-build).
HOST_OS := $(shell uname -s 2>/dev/null || echo unknown)
HOST_ARCH := $(shell uname -m 2>/dev/null || echo unknown)
ifeq ($(HOST_OS)-$(HOST_ARCH),Darwin-arm64)
DARWIN_HOST := 1
# The cold bootstrap writes build/alien-bootstrap; later builds self-host from build/alien-compiler.
BOOTSTRAP_BIN ?= $(if $(wildcard build/alien-compiler),build/alien-compiler,build/alien-bootstrap)
# Keep rendered source views opt-in until native regeneration is verified on macOS.
NO_RENDER ?= 1
MACOS_MINOS ?= 14.0
DARWIN_CC ?= $(CC)
DARWIN_LDFLAGS ?= -lpthread -lm
DARWIN_COMPILER_OPT ?= -O2
DARWIN_TOOL_OPT ?= -O1
DARWIN_LINK = "$(DARWIN_CC)" -arch arm64 -mmacosx-version-min=$(MACOS_MINOS)
DARWIN_OBJ_CLI = --call xa-compile-air-obj-cli -- --target aarch64-apple-darwin --minos $(MACOS_MINOS)
# tools/cli/xa_compiler_main.aln gives the object-built compiler the `--call <fn>` dispatcher of the Linux ELF runtime.
COMPILER_MAIN := tools/cli/xa_compiler_main.aln
TIMEOUT_120 := $(shell for t in timeout gtimeout; do if command -v $$t >/dev/null 2>&1; then echo "$$t 120"; break; fi; done)
else
BOOTSTRAP_BIN ?= build/alien-compiler
TIMEOUT_120 := timeout 120
endif
# GNU make splits prerequisite lists on spaces even when the recipe quotes the path.
empty :=
space := $(empty) $(empty)
compiler-prereq = $(subst $(space),\$(space),$(COMPILER))
BUILD_CACHE_DIR ?= .build_cache
XAO_CACHE_DIR ?= $(HOME)/.cache/alien-xao
XAO_WORKERS ?= 4
NO_CACHE ?= 0
NO_RENDER ?= 0
RENDER_JOBS ?= 4
# Shared content-addressable cache for derived files: the generated x86-64 template table (`make templates`) and the
# rendered views written by tools/scripts/render-src.aln. It lives in the git common directory, so every worktree of one
# checkout shares a single copy and a fresh worktree, branch switch or rebase installs those files instead of
# regenerating them. $ALIEN_DERIVED_CACHE overrides the location; NO_CACHE=1, $ALIEN_NO_DERIVED_CACHE=1 and
# $ALIEN_SCRIPT_NO_CACHE=1 bypass it. `make assemble` is a plain concatenation (about 0.1 s) and is never cached.
GIT_COMMON_DIR := $(shell git rev-parse --git-common-dir 2>/dev/null || true)
ifneq ($(strip $(ALIEN_DERIVED_CACHE)),)
ifeq ($(origin DERIVED_CACHE_DIR),undefined)
DERIVED_CACHE_DIR := $(ALIEN_DERIVED_CACHE)
endif
else
ifneq ($(strip $(GIT_COMMON_DIR)),)
DERIVED_CACHE_DIR ?= $(GIT_COMMON_DIR)/alien-derived-cache
else
DERIVED_CACHE_DIR ?= $(BUILD_CACHE_DIR)/derived
endif
endif
export DERIVED_CACHE_DIR
# abspath splits words, so prefix rather than normalize when the directory contains spaces.
override export ALIEN_DERIVED_CACHE := $(if $(findstring $(space),$(DERIVED_CACHE_DIR)),$(if $(filter /%,$(firstword $(DERIVED_CACHE_DIR))),,$(CURDIR)/)$(DERIVED_CACHE_DIR),$(abspath $(DERIVED_CACHE_DIR)))
ifneq ($(NO_CACHE),0)
override export ALIEN_NO_MACRO_CACHE := 1
endif
ifeq ($(ALIEN_SCRIPT_NO_CACHE),1)
override export ALIEN_NO_MACRO_CACHE := 1
endif
TMPL_SHARDS := $(addprefix src/xa_air_rt_x64_tmpl_,core.aln num.aln data.aln sys.aln sb.aln par.aln pal.aln)
TMPL_GEN_SRCS := tests/run_air_m4b_gen_templates.aln tests/air_m4b_gen_templates.aln \
	lib/str.aln lib/cli.aln lib/sh.aln lib/testkit.aln
COMPILER_MODULES := $(addprefix src/xa_,ir_asm.aln ir_asm_enc.aln obj_elf.aln obj_macho.aln obj_coff.aln obj_wasm.aln stdlib.aln stdlib_embed.aln air.aln air_fmt.aln air_verify.aln air_verify_term.aln air_verify_b.aln air_lower.aln air_lower_plan.aln air_lower_expr.aln air_lower_mod.aln air_lower_dual.aln air_lower_h2l.aln air_lower_h2l_ops.aln air_lower_h2l_flow.aln air_lower_tvec.aln ffi_abi.aln air_rt.aln air_rt_expand.aln air_rt_core.aln air_rt_core_str.aln air_rt_link.aln air_rt_link_b.aln air_rt_pal.aln air_rt_pal_ffi.aln air_rt_pal_lib.aln air_rt_pal_win.aln air_rt_w1_num.aln air_rt_w1_num_big.aln air_rt_w1_data.aln air_rt_w1_data_hamt_a.aln air_rt_w1_data_hamt_b.aln air_rt_w1_data_str.aln air_rt_w1_data_pvec.aln air_rt_w1_data_bytes.aln air_rt_w1_data_poly.aln air_rt_w1_data_aead.aln air_rt_w1_data_blake2b.aln air_rt_w1_data_sha1.aln air_rt_w1_data_hmac.aln air_rt_w1_data_modexp.aln air_rt_w1_data_siv.aln air_rt_w1_data_zc_crypto.aln air_rt_w1_sys.aln air_rt_w1_sys_gc.aln air_rt_w1_sys_gc_b.aln air_rt_w1_sys_io.aln air_rt_w1_fd.aln air_rt_w1_r5.aln air_rt_w1_uring.aln air_rt_w2_sb.aln air_rt_w2_sb_iso.aln air_rt_w2_par.aln air_rt_w2_par_lock.aln air_rt_w2_par_pool.aln air_rt_w2_par_tcp.aln air_rt_x64_tmpl.aln air_rt_x64_tmpl_core.aln air_rt_x64_tmpl_num.aln air_rt_x64_tmpl_data.aln air_rt_x64_tmpl_sys.aln air_rt_x64_tmpl_sb.aln air_rt_x64_tmpl_par.aln air_rt_x64_tmpl_pal.aln air_opt.aln air_opt_b.aln air_opt_airh.aln air_opt_sroa.aln air_opt_ipa.aln air_opt_ipa_ret.aln air_opt_airl_a.aln air_opt_airl_a2.aln air_opt_licm.aln air_opt_loop.aln air_opt_loop_vec.aln air_opt_loop_vec_u8.aln air_opt_loop_slp.aln air_opt_loop_bw.aln air_opt_kb.aln air_opt_airl_c.aln air_opt_airl_b.aln air_opt_pwf.aln air_ra.aln air_ra_live.aln air_ra_alloc.aln air_ra_emit.aln be_x64.aln be_x64_isel_a.aln be_x64_isel_a2.aln be_x64_isel_b.aln be_x64_isel_c.aln be_x64_term.aln be_x64_peep.aln be_x64_peep_b.aln be_x64_opts_a.aln be_x64_opts_a2.aln be_x64_opts_b.aln be_x64_api.aln be_x64_api_b.aln be_x64_tramp.aln be_x64_leaf.aln be_leaf_iv.aln be_leaf_rw.aln be_leaf_rw2.aln be_leaf_rw3.aln be_leaf_unify.aln be_leaf_splice.aln be_leaf_frame.aln be_leaf_mir.aln be_leaf_a64.aln be_leaf_unwind.aln be_leaf_meta.aln be_x64_media_leaf.aln be_x64_r5_leaf.aln be_a64.aln be_a64_asm_a.aln be_a64_asm_b.aln be_a64_elf.aln be_a64_abi.aln be_a64_isel_a.aln be_a64_isel_b.aln be_a64_term.aln be_a64_api_a.aln be_a64_api_b.aln be_a64_peep.aln be_a64_prog_a.aln be_a64_prog_b.aln be_a64_media_leaf.aln be_a64_r5_leaf.aln be_a64_r5_leaf_b.aln be_a64_tramp.aln be_wasm.aln be_wasm_isel.aln be_wasm_isel_b.aln be_wasm_vec.aln be_wasm_vec_b.aln be_wasm_diet.aln be_wasm_cfg.aln be_wasm_media_leaf.aln be_wasm_r5_leaf.aln comp_mac.aln comp_mac_struct.aln comp_newtype.aln comp_mac_match.aln comp_mpat.aln comp_mac_expand.aln comp_mac_expand_b.aln comp_mac_hygiene.aln comp_mac_module.aln comp_traits.aln comp_traits_mono.aln comp_traits_prepass.aln comp_traits_mp.aln comp_traits_at.aln comp_traits_xu.aln comp_tref.aln comp_trdyn.aln comp_types.aln comp_types_unify.aln comp_types_join.aln comp_types_bipoly.aln comp_types_apply.aln comp_types_chk.aln comp_types_strict.aln comp_nt_erase.aln comp_o2.aln comp_o2_rewrite.aln comp_o2_fbip.aln air_opt_r2.aln air_opt_r3.aln air_opt_r4.aln air_opt_lsr.aln air_opt_r5.aln air_opt_r6.aln air_opt_r7.aln air_opt_r8.aln comp_o2_noalloc.aln comp_caps.aln comp_caps_check.aln comp_borrow.aln comp_effclaim.aln comp_sym.aln comp_vecn.aln comp_vecn_lin.aln comp_vecn_unify.aln comp_refine.aln comp_refine_ctr.aln comp_rec.aln comp_rec_ty.aln comp_mty.aln comp_mod.aln comp_mod_b.aln comp_mod_xao.aln comp_mod_iface.aln comp_mod_macro.aln comp_mod_mprelude.aln comp_mod_mir.aln comp_mod_tramp.aln comp_mod_m4b.aln comp_mod_m4b_b.aln comp_mod_obj.aln comp_mod_freestanding.aln comp_modscope.aln comp_word.aln comp_aead_x64.aln comp_aead_simd_x64.aln comp_aead_a64.aln dwarf_cfi.aln dwarf.aln dwarf_obj.aln dwarf_stmt.aln dwarf_a64.aln dwarf_loc.aln acr_driver.aln acr_x64_switch.aln acr_a64_switch.aln acr_links.aln acr_runtime.aln acr_runtime_core.aln acr_runtime_sched.aln acr_dirty_io.aln acr_dirty_io_pool.aln acr_reactor.aln acr_reactor_uring.aln acr_reactor_core.aln acr_reactor_net.aln acr_reactor_node.aln acr_reactor_tcp.aln acr_uring_pbuf.aln acr_par.aln acr_pass.aln acr_compile.aln acr_compile_a64.aln)
COMPILER_SELFTEST_MODULES := $(addprefix tests/compiler/selftest/xa_,air_selftest.aln air_opt_selftest_a.aln air_opt_selftest_b.aln air_opt_selftest_c.aln air_opt_selftest_d.aln air_ra_rt_selftest.aln be_x64_selftest_a.aln be_x64_selftest_b.aln be_a64_selftest_a.aln be_a64_selftest_b.aln be_wasm_selftest.aln be_misc_selftest.aln be_leaf_fixtures.aln be_leaf_tests.aln be_leaf_tests_b.aln be_leaf_tests_c.aln acr_selftest.aln)
TMPL_NON_SHARD_MODULES := $(filter-out $(TMPL_SHARDS),$(COMPILER_MODULES))
# alien-render source shards, in concatenation order: shared core, shared Python/JS/TS/Rust renderer,
# then Compact, Go, Erlang, C++, Swift, Kotlin, the self-tests and finally the tools/xa_render.aln CLI driver.
RENDER_MODULES := $(addprefix tools/render/xa_render_,core.aln core_traits.aln core_types.aln t12.aln t15.aln t18.aln t18b.aln t21.aln t21c.aln t21a.aln py_js_ts_rust_expr.aln py_js_ts_rust_forms.aln py_js_ts_rust_decls.aln compact.aln go.aln go_forms.aln erl.aln erl_forms.aln cpp.aln cpp_forms.aln cpp_prelude.aln swift.aln swift_forms.aln kotlin.aln kotlin_forms.aln selftest.aln selftest_regress.aln selftest_sk.aln selftest_types.aln selftest_t15.aln selftest_t18.aln selftest_t18b.aln selftest_t21.aln selftest_t21c.aln selftest_t21a.aln) tools/xa_render.aln
# alien-air-eval source shards, in concatenation order: values/arithmetic core, memory + parser + runtime helpers,
# runtime-call/SIMD evaluation, instruction dispatch and step loop, the self-test suite, then the tools/xa_air_eval.aln
# CLI driver.
# Linker forms are assembled in their original order, from the scope scanner through the CLI driver.
XAO_LINKER_MODULES := tools/link/xa_xao_scope.aln tools/link/xa_xao_t15.aln tools/link/xa_xao_xu.aln tools/link/xa_xao_t18.aln tools/link/xa_xao_t21.aln tools/link/xa_xao_t21a.aln tools/xao_linker/xa_xao_objects.aln tools/xao_linker/xa_xao_elf.aln tools/xao_linker/xa_xao_abi_entry.aln tools/xao_linker/xa_xao_interfaces.aln tools/xao_linker/xa_xao_interfaces_b.aln tools/xao_linker/xa_xao_build.aln tools/xao_linker/xa_xao_build_b.aln tools/xao_linker/xa_xao_self_test.aln tools/xao_linker/xa_xao_cli.aln tools/xa_xao_linker.aln
# alien-eval source shards, in concatenation order: scope scanner, reference evaluator, CLI driver,
# word builtins, then the later language features and their suites.
EVAL_MODULES := tools/eval/xa_eval_scope.aln tools/eval/xa_eval_core.aln tools/eval/xa_eval_control.aln tools/eval/xa_eval_types.aln tools/eval/xa_eval_traits.aln tools/eval/xa_eval_hot.aln tools/eval/xa_eval_builtins.aln tools/eval/xa_eval_modules.aln tools/eval/xa_eval_validate.aln tools/eval/xa_eval_match.aln tools/eval/xa_eval_dispatch.aln tools/eval/xa_eval_tests_a.aln tools/eval/xa_eval_tests_b.aln tools/xa_eval_ext.aln tools/eval/xa_eval_word.aln tools/eval/xa_eval_t12.aln tools/eval/xa_eval_t12s.aln tools/eval/xa_eval_t12e.aln tools/eval/xa_eval_caps.aln tools/eval/xa_eval_t15.aln tools/eval/xa_eval_t15_rec.aln tools/eval/xa_eval_t18.aln tools/eval/xa_eval_t18b.aln tools/eval/xa_eval_t21.aln tools/eval/xa_eval_t21a.aln tools/eval/xa_eval_t11_tests.aln tools/eval/xa_eval_t12_tests.aln tools/eval/xa_eval_t15_tests.aln tools/eval/xa_eval_t18_tests.aln tools/eval/xa_eval_t18b_tests.aln tools/eval/xa_eval_t21_tests.aln tools/eval/xa_eval_t21a_tests.aln
AIR_EVAL_MODULES := $(addprefix tools/air_eval/xa_air_eval_,core.aln mem.aln exec.aln builtins.aln t21.aln selftest.aln) tools/xa_air_eval.aln
# alien-run source shards, in concatenation order: utilities/portability/discovery/cache-keys core, binary cache +
# compile/exec + CLI parsing + self-test suite, then the tools/xa_run.aln CLI driver.
RUN_MODULES := $(addprefix tools/run/xa_run_,core.aln exec.aln) tools/xa_run.aln
OPT_MODULES := $(addprefix tools/opt/xa_opt_,core.aln pure.aln laws_verify.aln egraph.aln rewrite.aln lean.aln selftest_a.aln selftest_b.aln selftest_t12.aln t15.aln t18b.aln t21.aln t21a.aln selftest_t15.aln t18.aln selftest_t18.aln selftest_t18b.aln selftest_t21.aln selftest_t21a.aln guard.aln) tools/xa_opt.aln
T9C_MODULES := $(addprefix tools/t9c/xa_t9c_,types.aln audit.aln)
VERIFY_MODULES := $(addprefix tools/verify/xa_verify_,parse.aln t12.aln t15.aln t18.aln t18a.aln t18b.aln t21.aln t21c.aln t21a.aln audit.aln kernel.aln vc.aln vc_eval.aln traits.aln t9c_raw.aln equiv.aln selftest.aln t12_selftest.aln t15_selftest.aln t18_selftest.aln t18a_selftest.aln t18b_selftest.aln t21_selftest.aln t21c_selftest.aln t21a_selftest.aln) tools/xa_verify.aln
VERIFY_MODULES := $(T9C_MODULES) $(VERIFY_MODULES)
LEAN_MODULES := $(addprefix tools/lean/xa_lean_,frontend.aln prelude_bytes.aln prelude.aln values.aln typed.aln contracts.aln modules.aln pipeline.aln mv.aln traits.aln t9c_ext.aln t12.aln t12_pass.aln t15.aln t18.aln t18a.aln t18b.aln t21.aln t21c.aln t21a.aln selftest_t12.aln selftest_t15.aln selftest_t18.aln selftest_t18a.aln selftest_t18b.aln selftest_t21.aln selftest_t21c.aln selftest_t21a.aln selftest_core.aln selftest_bytes.aln selftest_types.aln alien_s_prelude.aln alien_s_parse.aln alien_s_emit.aln alien_s_emit_b.aln alien_s_selftest.aln) tools/xa_lean.aln
LEAN_MODULES := $(T9C_MODULES) tools/verify/xa_verify_t21.aln $(LEAN_MODULES)
# alien-fmt source shards, in concatenation order: core/parser/analysis/flattening, macro folding, span-reindenting
# emitter, macro discovery, self-test suite, then the tools/xa_fmt.aln CLI driver.
FMT_MODULES := $(addprefix tools/fmt/xa_fmt_,core.aln fold.aln emit.aln discover.aln t15.aln t18.aln t18b.aln t21.aln t21a.aln selftest.aln) tools/xa_fmt.aln
IR_VERIFY_MODULES := tools/ir_verify/xa_irv_core.aln tools/ir_verify/xa_ir_verify_r2_03.aln $(addprefix tools/ir_verify/xa_irv_,dataflow.aln encoder.aln air.aln mir.aln mir_step.aln mir_policy.aln mir_interproc.aln a64.aln a64_csp.aln a64_csp_b.aln a64_csp_bind.aln a64_tier2.aln a64_frame.aln a64_frame_b.aln ct_air.aln ct.aln ct_a64.aln ct_zc.aln ct_leaf.aln ct_leaf_a64.aln ct_leaf_shim.aln tests_neg_a.aln tests_neg_b.aln tests_neg_c.aln tests_policy.aln tests_nhr.aln tests_a64.aln tests_a64_b.aln tests_a64_csp.aln elf_bind.aln fpre.aln tests_sip.aln tests_leaf.aln selftest.aln) tools/xa_ir_verify.aln
# alien CLI source shards, in concatenation order: core/parsing, daemon/JIT, compile/eval-fast, import/macro bundler,
# verification/pruner/streams, then the tools/xa_cli.aln driver.
CLI_MODULES := $(addprefix tools/alien_cli/xa_cli_,core.aln freestanding.aln warn_unreach.aln daemon_jit.aln compile.aln compile_b.aln bundle.aln verify.aln) tools/xa_cli.aln
# self-test source shards, in concatenation order: core/helpers, phase 0 scaffolding, phases 1-8,
# phases 9-13, phases 14-15, phases 16-17, phases 18+, then the tools/xa_self_test.aln CLI driver.
SELF_TEST_MODULES := $(addprefix tools/self_test/xa_st_,core.aln phase0.aln phases1_8.aln phases9_13.aln phases14_15.aln phases16_17.aln phases18plus.aln t21c.aln t21a.aln) tools/xa_self_test.aln
# alien-fuzz source shards, in concatenation order: Wave-T18 generator/validator shard, then tools/xa_fuzz.aln driver.
FUZZ_MODULES := tools/fuzz/xa_fuzz_t18.aln tools/fuzz/xa_fuzz_t21.aln tools/xa_fuzz.aln

# Cache primitives. Test the host once in Make, rather than probing GNU/BSD options on every cache access.
ifeq ($(HOST_OS),Darwin)
define CACHE_OS_SH
_st_ua() { _ua=$$(stat -f '%u:%Mp%Lp' -- "$$1") && printf '%s\n' "$$_ua" | sed 's/:0*\([0-7]\)/:\1/'; }; \
_st_u() { stat -f %u -- "$$1"; }; \
_st_sz() { stat -f %z -- "$$1"; }; \
_sha_raw() { shasum -a 256 -- "$$@"; }; \
_comp_id() { :; }; \
_apple_link() { \
	case "$$1" in /tmp|/var) ;; *) return 1;; esac; \
	[ "$$(_st_u "$$1")" = 0 ] || return 1; \
	case "$$(readlink "$$1")" in "private$$1"|"/private$$1") ;; *) return 1;; esac; \
	for _priv in /private "/private$$1"; do \
		[ -d "$$_priv" ] && [ ! -L "$$_priv" ] && [ "$$(_st_u "$$_priv")" = 0 ] || return 1; \
	done; }; \
_rp_finish() { printf '%s\n' "$$1"; }
endef
else
define CACHE_OS_SH
_st_ua() { stat -c '%u:%a' -- "$$1"; }; \
_st_u() { stat -c %u -- "$$1"; }; \
_st_sz() { stat -c %s -- "$$1"; }; \
_sha_raw() { sha256sum -- "$$@"; }; \
_comp_id() { stat -Lc '%d.%i.%s.%y.%z' -- "$$1"; }; \
_apple_link() { return 1; }; \
_rp_finish() { realpath -m -- "$$1"; }
endef
endif

# Walk even components later canceled by '..', and lstat dangling links too. The walk also handles missing
# parents on BSD, whose realpath has no -m. On Linux retain GNU realpath for the final canonicalization.
define CACHE_PORTABLE_SH
$(CACHE_OS_SH); \
_cm_d() { chmod -- 0700 "$$1"; }; \
_sha256() { \
	if [ "$$#" = 0 ]; then _raw=$$(_sha_raw); else _raw=$$(_sha_raw < "$$1"); fi || return 1; \
	_sum=$${_raw%% *}; \
	case "$$_sum" in ''|*[!0-9a-f]*) return 1;; esac; \
	[ "$${#_sum}" = 64 ] && printf '%s\n' "$$_sum"; }; \
_hash_files() { for _hf do _sha256 "$$_hf" || return 1; done; }; \
_rp_m() ( \
	[ -n "$$1" ] || exit 1; \
	case "$$1" in /*) _rest=$$1;; *) _cwd=$$(pwd -P) || exit 1; _rest=$$_cwd/$$1;; esac; \
	_p=; while [ -n "$$_rest" ]; do \
		_piece=$${_rest%%/*}; case "$$_rest" in */*) _rest=$${_rest#*/};; *) _rest=;; esac; \
		case "$$_piece" in ''|.) continue;; ..) _p=$${_p%/*}; continue;; esac; \
		_nx=$$_p/$$_piece; \
		if [ -L "$$_nx" ]; then _apple_link "$$_nx" || exit 1; _nx=/private$$_nx; fi; \
		if [ -n "$$_rest" ] && [ -e "$$_nx" ] && [ ! -d "$$_nx" ]; then exit 1; fi; \
		_p=$$_nx; \
	done; _rp_finish "$${_p:-/}" ); \
_cache_dir_ready() { [ -d "$$1" ] && [ ! -L "$$1" ] && [ "$$(_st_ua "$$1" 2>/dev/null)" = "$$2:700" ]; }; \
_cache_dir_create() { \
	[ ! -L "$$1" ] || return 1; \
	if [ ! -e "$$1" ]; then (umask 077; mkdir -p -- "$$1") || return 1; fi; \
	_cache_dir_ready "$$1" "$$2"; }
endef

# Shell helpers for the build/XAO caches (expanded at the top of each cache recipe).
#  cache_mark DIR FRESH: atomically drop the ownership marker .alien-cache-marker (mode 600 whatever the caller's umask,
#     so alien-link accepts the cache dir) that `make clean-cache` requires, only when the Makefile just created DIR
#     (FRESH=1) or DIR is empty / holds nothing but cache-shaped entries.
#  cache_store SRC DEST: atomically publish DEST.sha256 BEFORE DEST (mode 755) so concurrent `make -j` readers never see
#     an entry without its verified sidecar.
#  cache_fetch ENTRY DEST TMPL [refresh]: install only verified bytes; refresh an identical leaf target's mtime
#     only when requested, so an unchanged compiler (or CLI used by the runner) never invalidates dependents.
#  comp_sha COMPILER CACHE_DIR: memoize only where stat exposes nanosecond mtime and ctime (GNU).
define CACHE_SH
$(CACHE_PORTABLE_SH); \
cache_init() { \
	[ "$(NO_CACHE)" = 0 ] && cache_dir=$$(_rp_m "$$cache_dir") && [ "$$cache_dir" != / ] || return 1; \
	uid=$$(id -u) || return 1; fresh=0; [ -e "$$cache_dir" ] || fresh=1; \
	_cache_dir_create "$$cache_dir" "$$uid" || return 1; cache_mark "$$cache_dir" "$$fresh"; }; \
cache_mark() { _d="$$1"; { [ -e "$$_d/.alien-cache-marker" ] || [ -L "$$_d/.alien-cache-marker" ]; } && return 0; if [ "$$2" != 1 ]; then for _e in "$$_d"/* "$$_d"/.[!.]*; do [ -e "$$_e" ] || [ -L "$$_e" ] || continue; case "$${_e##*/}" in compiler-*|tool-*|render-stamps|scripts|derived|.comp-sha*|.tmp.*) ;; *) return 0;; esac; done; fi; _mt=$$(mktemp "$$_d/.tmp.mark.XXXXXX") || return 0; if ( umask 077; printf 'alien cache directory created by the Makefile; make clean-cache may delete it\n' > "$$_mt" ) && chmod -- 0600 "$$_mt" && mv -f -- "$$_mt" "$$_d/.alien-cache-marker"; then _mt=""; else rm -f -- "$$_mt"; _mt=""; fi; return 0; }; \
cache_store() { \
	_cache_dir_ready "$$cache_dir" "$$uid" || return 1; \
	[ ! -d "$$2" ] && [ ! -d "$$2.sha256" ] || return 1; \
	ctmp=$$(mktemp "$$cache_dir/.tmp.XXXXXX") || return 1; \
	stmp=$$(mktemp "$$cache_dir/.tmp.XXXXXX") || { rm -f -- "$$ctmp"; ctmp=""; return 1; }; \
	if cp -p -- "$$1" "$$ctmp" && chmod -- 0755 "$$ctmp" && stored_sha=$$(_sha256 "$$ctmp") && \
	   printf '%s\n' "$$stored_sha" > "$$stmp" && mv -f -- "$$stmp" "$$2.sha256"; then \
		stmp=""; if mv -f -- "$$ctmp" "$$2"; then ctmp=""; return 0; fi; rm -f -- "$$2.sha256"; \
	fi; [ -z "$$ctmp" ] || rm -f -- "$$ctmp"; [ -z "$$stmp" ] || rm -f -- "$$stmp"; ctmp=""; stmp=""; return 1; }; \
cache_fetch() { \
	[ -f "$$1" ] && [ ! -L "$$1" ] && [ -x "$$1" ] && [ "$$(_st_u "$$1" 2>/dev/null)" = "$$uid" ] || return 1; \
	_error="failed to install cache entry $$1 at $$2"; \
	if tmp=$$(mktemp "$$3") && cp -P -- "$$1" "$$tmp" 2>/dev/null && [ ! -L "$$tmp" ]; then \
		if [ ! -f "$$1.sha256" ] || [ -L "$$1.sha256" ] || \
		   ! _got=$$(_sha256 "$$tmp") || [ "$$(cat -- "$$1.sha256" 2>/dev/null)" != "$$_got" ]; then \
			_error="entry $$1 failed its sha256 check (missing/corrupt sidecar)"; \
		elif [ -f "$$2" ] && [ ! -L "$$2" ] && [ "$$(_st_ua "$$2" 2>/dev/null)" = "$$uid:755" ] && cmp -s "$$tmp" "$$2"; then \
			if { [ "$${4:-}" != refresh ] || touch -c -- "$$2"; } && rm -f -- "$$tmp"; then tmp=""; return 0; fi; \
		elif [ ! -d "$$2" ] && chmod -- 0755 "$$tmp" && mv -f -- "$$tmp" "$$2"; then tmp=""; return 0; fi; \
	fi; \
	if [ -n "$$tmp" ] && rm -f -- "$$tmp"; then tmp=""; fi; \
	printf '[CACHE] %s; rebuilding\n' "$$_error" >&2; return 1; }; \
comp_sha() { \
	_cid=$$(_comp_id "$$1" 2>/dev/null | tr ' :+/' '____'); \
	[ -n "$$_cid" ] || { _sha256 "$$1"; return; }; _cf="$$2/.comp-sha.$$_cid"; \
	if [ -f "$$_cf" ] && [ ! -L "$$_cf" ]; then \
		_cs=$$(cat -- "$$_cf" 2>/dev/null || true); case "$$_cs" in *[!0-9a-f]*) ;; *) \
			if [ "$${#_cs}" = 64 ]; then printf '%s\n' "$$_cs"; return 0; fi;; esac; \
	fi; \
	_cs=$$(_sha256 "$$1") || return 1; _ct=$$(mktemp "$$2/.tmp.cs.XXXXXX" 2>/dev/null || true); \
	if [ -n "$$_ct" ]; then \
		if ! { printf '%s\n' "$$_cs" > "$$_ct" && chmod -- 0600 "$$_ct" && mv -f -- "$$_ct" "$$_cf"; }; then rm -f -- "$$_ct"; fi; \
		_ct=""; \
	fi; printf '%s\n' "$$_cs"; }
endef

TOOL_PATH := $(CURDIR)/build:$$HOME/.local/bin:$$HOME/.local/lean4/bin:$$HOME/.elan/bin:$$HOME/.cargo/bin:$$PATH

# Shell helpers for the shared derived cache (expanded at the top of each derived-cache recipe). DERIVED_CACHE_DIR is
# exported, so the recipes read it from the environment and a path holding shell metacharacters is never re-expanded.
#  derived_dir SUB: print a prepared mode-0700 $DERIVED_CACHE_DIR/SUB owned by this user, or nothing when the cache is
#     bypassed (NO_CACHE=1, $ALIEN_NO_DERIVED_CACHE=1, $ALIEN_SCRIPT_NO_CACHE=1) or the directory is unusable. It drops
#     the .alien-cache-marker that `make clean-cache` requires only into a directory holding nothing but cache entries.
#  derived_fetch ENTRY DEST TMPL: install ENTRY into DEST by atomic rename, only when its 64-hex ENTRY.sha256 sidecar
#     matches the bytes actually copied.
#  derived_store SRC ENTRY: copy first, then hash the copy, and publish ENTRY.sha256 BEFORE ENTRY, so a concurrent
#     reader never sees an entry whose sidecar is missing, stale or unverifiable.
#  derived_trim DIR KEEP: drop the least recently modified entries of DIR beyond KEEP, each with its sidecar.
define DERIVED_SH
$(CACHE_PORTABLE_SH); \
derived_dir() { \
	if [ "$(NO_CACHE)" != 0 ] || [ "$${ALIEN_NO_DERIVED_CACHE:-0}" = 1 ] || [ "$${ALIEN_SCRIPT_NO_CACHE:-0}" = 1 ]; then return 0; fi; \
	_dc=$$(_rp_m "$${DERIVED_CACHE_DIR:-}" 2>/dev/null) && [ "$$_dc" != / ] || return 0; \
	_du=$$(id -u) || return 0; _fresh=0; [ -e "$$_dc" ] || _fresh=1; \
	_cache_dir_create "$$_dc" "$$_du" && _cache_dir_create "$$_dc/$$1" "$$_du" || return 0; \
	derived_mark "$$_dc" "$$_fresh"; printf '%s' "$$_dc/$$1"; }; \
derived_mark() { { [ -e "$$1/.alien-cache-marker" ] || [ -L "$$1/.alien-cache-marker" ]; } && return 0; \
	if [ "$$2" != 1 ]; then \
		for _e in "$$1"/* "$$1"/.[!.]*; do [ -e "$$_e" ] || [ -L "$$_e" ] || continue; \
			case "$${_e##*/}" in assemble|templates|render|doclinks|.tmp.*) ;; macros) [ ! -L "$$_e" ] && [ -f "$$_e/.alien-cache-marker" ] && [ ! -L "$$_e/.alien-cache-marker" ] || return 0 ;; *) return 0;; esac; \
		done; \
	fi; \
	_mt=$$(mktemp "$$1/.tmp.mark.XXXXXX" 2>/dev/null) || return 0; \
	if ( umask 077; printf 'alien cache directory created by the Makefile; make clean-cache may delete it\n' > "$$_mt" ) && chmod -- 0600 "$$_mt" && mv -f -- "$$_mt" "$$1/.alien-cache-marker"; then _mt=""; else rm -f -- "$$_mt"; _mt=""; fi; \
	return 0; }; \
derived_fetch() { { [ -n "$$1" ] && [ -f "$$1" ] && [ ! -L "$$1" ] && [ -f "$$1.sha256" ] && [ ! -L "$$1.sha256" ] && [ ! -L "$$2" ]; } || return 1; \
	_want=$$(cat -- "$$1.sha256" 2>/dev/null) || _want=""; \
	case "$$_want" in *[!0-9a-f]*|"") return 1 ;; esac; \
	[ "$${#_want}" = 64 ] || return 1; \
	dtmp=$$(mktemp "$$3") || return 1; \
	if cp -P -- "$$1" "$$dtmp" && [ ! -L "$$dtmp" ] && _got=$$(_sha256 "$$dtmp") && [ "$$_want" = "$$_got" ] && chmod -- 0644 "$$dtmp" && mv -f -- "$$dtmp" "$$2"; then dtmp=""; return 0; fi; \
	rm -f -- "$$dtmp"; dtmp=""; echo "[CACHE] derived entry $$1 failed its sha256 check; regenerating" >&2; return 1; }; \
derived_store() { { [ -n "$$2" ] && [ -f "$$1" ] && [ ! -L "$$1" ]; } || return 1; _sd=$$(dirname -- "$$2"); \
	s1=$$(mktemp "$$_sd/.tmp.XXXXXX") || return 1; \
	s2=$$(mktemp "$$_sd/.tmp.XXXXXX") || { rm -f -- "$$s1"; s1=""; return 1; }; \
	if cp -- "$$1" "$$s2" && chmod -- 0600 "$$s1" "$$s2" && _sha256 "$$s2" > "$$s1" && mv -f -- "$$s1" "$$2.sha256"; then \
		s1=""; if mv -f -- "$$s2" "$$2"; then s2=""; return 0; fi; rm -f -- "$$2.sha256"; \
	fi; \
	[ -z "$$s1" ] || rm -f -- "$$s1"; [ -z "$$s2" ] || rm -f -- "$$s2"; s1=""; s2=""; return 1; }; \
derived_trim() { { [ -n "$$1" ] && [ -d "$$1" ] && [ ! -L "$$1" ]; } || return 0; \
	_n=$$(ls -1 -- "$$1" 2>/dev/null | grep -c '\.aln$$' || true); \
	[ "$$_n" -gt "$$2" ] || return 0; \
	ls -1t -- "$$1" 2>/dev/null | grep '\.aln$$' | tail -n +$$(($$2 + 1)) | while IFS= read -r _f; do \
		case "$$_f" in ''|.*) continue;; esac; rm -f -- "$$1/$$_f" "$$1/$$_f.sha256"; \
	done; return 0; }
endef

SCRIPT_CACHE_SH = $(CACHE_SH); cache_dir="$(BUILD_CACHE_DIR)"; \
if cache_init; then export ALIEN_SCRIPT_CACHE="$$cache_dir/scripts"; \
else export ALIEN_SCRIPT_NO_CACHE=1; fi

ifdef DARWIN_HOST
# render-src rejects symlinked paths and expects mode 0700 for its stamps. Prepare a physical stamp path here
# so BSD chmod never sees the Linux-oriented symbolic-mode invocation when the stamp directory is cold.
define darwin-render-stamps
force=; if [ "$(NO_CACHE)" != 0 ]; then force=--force; fi; \
if [ -z "$$force" ] && rst=$$(_rp_m "$(BUILD_CACHE_DIR)/render-stamps") && _cache_dir_create "$$rst" "$$(id -u)"; then :; \
else \
	rraw=$$(mktemp -d); trap 'rm -rf -- "$$rraw"' EXIT; trap 'exit 1' HUP INT TERM; rst=$$(_rp_m "$$rraw"); \
fi
endef

define run-render-src
set -eu; $(SCRIPT_CACHE_SH); $(darwin-render-stamps); \
PATH="$(TOOL_PATH)" RENDER_BIN=build/alien-render STAMP_DIR="$$rst" ./tools/scripts/render-src.aln $$force -j "$(RENDER_JOBS)"
endef
else
define run-render-src
set -eu; $(SCRIPT_CACHE_SH); \
if [ "$(NO_CACHE)" = "0" ]; then \
	PATH="$(TOOL_PATH)" RENDER_BIN=build/alien-render STAMP_DIR="$(BUILD_CACHE_DIR)/render-stamps" ./tools/scripts/render-src.aln -j "$(RENDER_JOBS)"; \
else \
	rst=$$(mktemp -d); trap 'rm -rf -- "$$rst"' EXIT; trap 'exit 1' HUP INT TERM; _cm_d "$$rst"; \
	PATH="$(TOOL_PATH)" RENDER_BIN=build/alien-render STAMP_DIR="$$rst" ./tools/scripts/render-src.aln --force -j "$(RENDER_JOBS)"; \
fi
endef
endif

.PHONY: all check deps compiler compiler-fast tools render-src test test-mt test-lib test-lib-fast test-web test-mvc test-mvc-fast test-acr test-acr-a64 verify-acr verify-mvc verify-os verify-os-extract verify-os-unified-extract verify-alien-s-extract verify-os-capstone test-alienfs test-alienfs-hw-storage test-alienfs-hw-storage-release test-alienfs-modularity test-alienfs-extensions test-alienfs-desktop-sync test-os-desktop-browser bench-alienfs verify-alienfs verify-aliennet test-aliennet bench-aliennet verify-alienboot bench-alienboot verify-alienhal test-os-hal bench-alienhal test-os-unified test-os-capstone test-os-capstone-v21 test-os-capstone-pq test-os-capstone-aosw1 test-os-capstone-aosw3 test-os-capstone-aosw4 test-os-capstone-dyn-pkg verify-interlock verify-ml crypto-extract verify-crypto-lean verify-crypto bench-acr fuzz verify examples bench update-bench-docs sync-doc-links bootstrap stage0-smoke assemble air-m2-selftest air-m3-selftest air-m4b-selftest air-m4b-jit-selftest air-m5a-selftest air-m5b-selftest air-m6-selftest air-m6-selfhost check-deps check-test-hygiene check-perf-guard check-perf-guard-quick check-perf-guard-diff bisect-perf-guard setup-deps setup-git-merge clean clean-cache test-db test-db-mobile test-audio-rt verify-audio-rt test-game verify-game games-site test-dw test-touch test-touch-native-codegen test-browser test-ml-cpu test-sanitizers verify-web-core verify-wave6 verify-wave7 verify-wave75 verify-wave8 verify-db verify-db-mobile verify-media verify-dw verify-playground verify-touch verify-browser verify-contracts verify-domains verify-os-ui test-os-desktop test-media bench-media test-os-unified-a64 test-os-wasm verify-os-whole-access test-os-whole-access verify-alienvault test-os-vault

all: build/alien-compiler tools
ifeq ($(NO_RENDER),0)
all: render-src
endif

# Both goals share one renderer invocation; parallel `make all render-src` must not run it twice.
render-src: build/alien-compiler build/alien build/alien-render build/alien-run
	@$(run-render-src)

build:
	@mkdir -p build

# An explicit compiler goal checks the cache even when the target is up to date; NO_CACHE=1 re-verifies the fixed point.
compiler: build/alien-compiler
ifneq ($(filter compiler,$(MAKECMDGOALS)),)
.PHONY: force-compiler
COMPILER_FORCE := force-compiler
endif

# Incremental per-module .xao dev build of the compiler (cross-file macros + .xao cache)
compiler-fast: build/alien-compiler-fast

build/alien-compiler-fast: $(COMPILER_MODULES) | build build/alien-link
	@set -eu; \
	if [ ! -x "$(BOOTSTRAP_BIN)" ]; then \
		echo "No native bootstrap compiler found; run 'make bootstrap' once on a fresh machine."; \
		exit 1; \
	fi; \
	stage=""; tmp=""; \
	trap '[ -z "$$tmp" ] || rm -f -- "$$tmp"; [ -z "$$stage" ] || rm -rf -- "$$stage"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	$(CACHE_SH); stage=$$(mktemp -d); _cm_d "$$stage"; \
	if [ "$(NO_CACHE)" = 0 ] && [ "$(HOST_OS)" != Darwin ]; then \
		xao_dir="$(XAO_CACHE_DIR)"; \
		if [ -L "$$xao_dir" ]; then echo "Refusing symlinked XAO_CACHE_DIR: $$xao_dir" >&2; exit 1; fi; \
		xfresh=0; [ -e "$$xao_dir" ] || xfresh=1; \
		mkdir -p -m 700 -- "$$xao_dir"; _cm_d "$$xao_dir"; cache_mark "$$xao_dir" "$$xfresh"; \
	else \
		xao_dir="$$stage/.xao_cache"; \
	fi; \
	for m in $(COMPILER_MODULES); do printf '%s/%s\n' "$(CURDIR)" "$$m"; done > "$$stage/compiler.manifest"; \
	build/alien-link --manifest "$$stage/compiler.manifest" --out-elf "$$stage/alien-compiler-fast" --compiler "$(BOOTSTRAP_BIN)" --cache-dir "$$xao_dir" --workers "$(XAO_WORKERS)"; \
	tmp=$$(mktemp build/.cfast.XXXXXX); \
	cp -p -- "$$stage/alien-compiler-fast" "$$tmp" && chmod -- 0755 "$$tmp" && mv -f -- "$$tmp" "$@"; \
	tmp=""

ifdef DARWIN_HOST
# Native macOS Apple Silicon Stage-1 -> Stage-2 -> Stage-3: each stage compiles src/xa_compiler_all.aln plus the
# `--call` dispatcher (COMPILER_MAIN) to an arm64 Mach-O object with xa-compile-air-obj-cli and links it with clang;
# the fixed point is exact Mach-O object identity, stage2.o == stage3.o.
define compiler-stages
printf '%s\n' "$<" "$(COMPILER_MAIN)" > "$$stages/compiler.manifest"; \
comp="$(BOOTSTRAP_BIN)"; \
for s in 1 2 3; do \
	"$$comp" $(DARWIN_OBJ_CLI) $(DARWIN_COMPILER_OPT) --aln-manifest "$$stages/compiler.manifest" \
		--out-obj "$$stages/stage$$s.o" > /dev/null; \
	echo "[Stage-$$s] $$stages/stage$$s.o ($$(_st_sz "$$stages/stage$$s.o") B, built by $$comp)"; \
	if [ "$$s" != 3 ]; then \
		$(DARWIN_LINK) "$$stages/stage$$s.o" -o "$$stages/stage$$s" $(DARWIN_LDFLAGS); \
		comp="$$stages/stage$$s"; \
	fi; \
done; \
cmp "$$stages/stage2.o" "$$stages/stage3.o"; \
if cmp -s "$$stages/stage1.o" "$$stages/stage2.o"; then s12="Stage-1 == Stage-2 == Stage-3"; else s12="Stage-2 == Stage-3"; fi; \
fixed_point="Native macOS arm64 fixed point verified ($$s12 Mach-O objects)"
endef

# Include the effective compile and link commands in Mach-O keys, separate from packed ELF keys.
sh-quote = '$(subst ','"'"',$(1))'
cache-platform = _cc_ver=$$("$(DARWIN_CC)" --version 2>/dev/null) && \
	platform=$$(printf '%s\n' Darwin-arm64 "$$_cc_ver" $(call sh-quote,$(DARWIN_OBJ_CLI) $(1)) \
		$(call sh-quote,$(DARWIN_LINK) $(DARWIN_LDFLAGS)) "$${SDKROOT:-}" "$${DEVELOPER_DIR:-}" | _sha256)
else
define compiler-stages
"$(BOOTSTRAP_BIN)" --call xa-compile-air-m4b-elf-packed --aln-file-arg "$<" --out-elf "$$stages/stage1"; \
"$$stages/stage1" --call xa-compile-air-m4b-elf-packed --aln-file-arg "$<" --out-elf "$$stages/stage2"; \
"$$stages/stage2" --call xa-compile-air-m4b-elf-packed --aln-file-arg "$<" --out-elf "$$stages/stage3"; \
cmp "$$stages/stage2" "$$stages/stage3"; fixed_point="Fixed point verified"
endef
cache-platform = platform="$(HOST_OS)-$(HOST_ARCH)"
endif

build/alien-compiler: src/xa_compiler_all.aln $(COMPILER_MAIN) $(COMPILER_FORCE) | build
	@if [ ! -x "$(BOOTSTRAP_BIN)" ]; then \
		echo "No native bootstrap compiler found; run 'make bootstrap' once on a fresh machine."; \
		exit 1; \
	fi
	@set -eu; cache_dir="$(BUILD_CACHE_DIR)"; cpath=""; staging=""; $(CACHE_SH); $(CACHE_TRAPS); \
	compiler_key() { printf 'compiler-v3\n%s\n%s\n%s\n' "$$platform" "$$1" "$$src_sha" | _sha256; }; \
	if cache_init && $(call cache-platform,$(DARWIN_COMPILER_OPT)) && \
	   src_sha=$$(_hash_files "$<" $(COMPILER_MAIN)) && b_sha=$$(comp_sha "$(BOOTSTRAP_BIN)" "$$cache_dir") && \
	   ckey=$$(compiler_key "$$b_sha"); then \
		cpath="$$cache_dir/compiler-$$ckey"; \
		if cache_fetch "$$cpath" "$@" build/.cached.XXXXXX; then \
			echo "[CACHE HIT] $@ from $$cache_dir (SHA-256 checked; use NO_CACHE=1 to re-verify the fixed point)"; exit 0; \
		fi; \
	fi; \
	staging=$$(mktemp -d build/.bootstrap.XXXXXX); stages="$$staging"; $(compiler-stages); \
	if [ -n "$$cpath" ] && cache_store "$$stages/stage2" "$$cpath" && \
	   ckey2=$$(compiler_key "$$stored_sha") && [ "$$ckey2" != "$$ckey" ]; then \
		cache_store "$$stages/stage2" "$$cache_dir/compiler-$$ckey2" || true; \
	fi; \
	if [ -f "$@" ] && [ ! -L "$@" ] && [ -x "$@" ] && cmp -s "$$stages/stage2" "$@"; then \
		rm -f -- "$$stages/stage2"; \
	else \
		[ ! -d "$@" ] && chmod -- 0755 "$$stages/stage2" && mv -f -- "$$stages/stage2" "$@" || exit 1; \
	fi; \
	echo "[OK] $$fixed_point: $@ ($$(_st_sz "$@") B)"

ifdef DARWIN_HOST
# Native macOS tool build: an arm64 Mach-O object from the live compiler, linked with clang. The ELF entry argument
# picks only the eval variant: xa-compile-air-m4b-elf-eval maps to --eval-host (the host actor stash ops).
define build-native-tool
"$(COMPILER)" $(DARWIN_OBJ_CLI) $(DARWIN_TOOL_OPT) $(if $(filter xa-compile-air-m4b-elf-eval,$(1)),--eval-host) \
	--file "$<" --out-obj "$$staging/tool.o" > /dev/null; \
$(DARWIN_LINK) "$$staging/tool.o" -o "$$staging/tool" $(DARWIN_LDFLAGS)
endef
else
build-native-tool = "$(COMPILER)" --call "$(1)" --aln-file-arg "$<" --out-elf "$$staging/tool"
endif

CACHE_TRAPS = tmp=""; ctmp=""; stmp=""; _mt=""; _ct=""; \
trap '[ -z "$$tmp" ] || rm -f -- "$$tmp"; [ -z "$$ctmp" ] || rm -f -- "$$ctmp"; [ -z "$$stmp" ] || rm -f -- "$$stmp"; [ -z "$$_mt" ] || rm -f -- "$$_mt"; [ -z "$$_ct" ] || rm -f -- "$$_ct"; [ -z "$$staging" ] || rm -rf -- "$$staging"' EXIT; \
trap 'exit 1' HUP INT TERM

# Arguments: cache identity, ordered source inputs, build command (writes staging/tool).
define cached-tool
set -eu; cache_dir="$(BUILD_CACHE_DIR)"; cpath=""; staging=""; $(CACHE_SH); $(CACHE_TRAPS); \
if cache_init && $(call cache-platform,$(DARWIN_TOOL_OPT)) && \
   c_sha=$$(comp_sha "$(COMPILER)" "$$cache_dir") && src_sha=$$(_hash_files $(2)) && \
   ckey=$$(printf 'tool-v3\n%s\n%s\n%s\n%s\n' "$$platform" "$$c_sha" "$(1)" "$$src_sha" | _sha256); then \
	cpath="$$cache_dir/tool-$$ckey"; \
	if cache_fetch "$$cpath" "$@" build/.toolc.XXXXXX $(if $(filter build/alien,$@),,refresh); then exit 0; fi; \
fi; \
staging=$$(mktemp -d build/.tool.XXXXXX); $(3); \
if [ -n "$$cpath" ]; then cache_store "$$staging/tool" "$$cpath" || true; fi; \
[ ! -d "$@" ] && mv -f -- "$$staging/tool" "$@" || { echo "error: $@ is a directory" >&2; exit 1; }
endef

compile-native-tool = $(call cached-tool,$(1),"$<",$(call build-native-tool,$(1)))

# On-demand selftest compiler (Linux-only; macOS dispatches selftests via tests/multi_target/darwin_portable_test.aln):
# concatenates the shipped compiler aggregate with the evicted compiler selftest modules (never part of
# build/alien-compiler or Stage-1/2/3 bootstrap) and builds a SHA-256-cached binary in build/.
SELFTEST_COMPILER_DEP := $(if $(DARWIN_HOST),,build/alien-compiler-selftest)
.PHONY: force-selftest-dir-guard
force-selftest-dir-guard:

build/xa_compiler_selftest_all.aln: src/xa_compiler_all.aln $(COMPILER_SELFTEST_MODULES) Makefile $(if $(wildcard build/xa_compiler_selftest_all.aln/.),force-selftest-dir-guard) | build
	@set -eu; [ ! -d "$@" ] || { echo "error: $@ is a directory" >&2; exit 1; }; \
	tmp=$$(mktemp build/.xa_compiler_selftest_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in src/xa_compiler_all.aln $(COMPILER_SELFTEST_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	[ ! -d "$@" ] && mv -f -- "$$tmp" "$@" || { echo "error: $@ is a directory" >&2; exit 1; }

ifdef DARWIN_HOST
.PHONY: build/alien-compiler-selftest
build/alien-compiler-selftest:
	@echo "build/alien-compiler-selftest is Linux-only (macOS dispatches selftests via tests/multi_target/darwin_portable_test.aln)" >&2; exit 1
else
build/alien-compiler-selftest: build/xa_compiler_selftest_all.aln $(compiler-prereq) $(if $(wildcard build/alien-compiler-selftest/.),force-selftest-dir-guard) | build
	@[ ! -d "$@" ] || { echo "error: $@ is a directory" >&2; exit 1; }
	@$(call cached-tool,xa-compile-air-m4b-elf-packed,"$<",$(call build-native-tool,xa-compile-air-m4b-elf-packed))
endif

# Build the native Alien tools (ordered LPT for optimal `make -j` scheduling).
tools: build/alien-test build/alien build/alien-lean build/alien-air-eval build/alien-verify build/alien-eval build/alien-render build/alien-link build/alien-opt build/alien-fmt build/alien-ir-verify build/alien-fuzz build/alien-run build/alien-runner build/alien-mvc build/alien-pkg

build/xa_cli_all.aln: $(CLI_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_cli_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(CLI_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien: build/xa_cli_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

# Assemble one compilation unit for both the Linux ELF and Darwin Mach-O tool recipes.
build/xa_xao_linker_all.aln: $(XAO_LINKER_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_xao_linker_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(XAO_LINKER_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-link: build/xa_xao_linker_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

# EVAL_MODULES preserves source order so macros precede their uses, including xae-def-b* in xa_eval_word.aln.
# Keep tests/multi_target/macos_host_test.aln's Make-free assembly in the same order. The gitignored
# build/xa_eval_all.aln is the first prerequisite so the tool cache key covers all shards.
build/xa_eval_all.aln: $(EVAL_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_eval_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(EVAL_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-eval: build/xa_eval_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-eval)

# alien-air-eval is split across tools/air_eval/*.aln shards plus the tools/xa_air_eval.aln driver (last: every macro
# a shard uses is defined above it). They are concatenated in AIR_EVAL_MODULES order, with one newline between shards,
# into the gitignored build/xa_air_eval_all.aln, which is the first prerequisite so the tool cache key covers all shards.
build/xa_air_eval_all.aln: $(AIR_EVAL_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_air_eval_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(AIR_EVAL_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-air-eval: build/xa_air_eval_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

build/xa_opt_all.aln: $(OPT_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_opt_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(OPT_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-opt: build/xa_opt_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

build/xa_self_test_all.aln: $(SELF_TEST_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_self_test_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(SELF_TEST_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-test: build/xa_self_test_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

build/xa_lean_all.aln: $(LEAN_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_lean_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(LEAN_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-lean: build/xa_lean_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

build/xa_verify_all.aln: $(VERIFY_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_verify_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(VERIFY_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-verify: build/xa_verify_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

# alien-render is split across tools/render/*.aln shards plus the tools/xa_render.aln driver (last: every macro a
# shard uses is already defined above it). They are concatenated with newline separators into the gitignored
# build/xa_render_all.aln, which is the single compilation unit the renderer has always been.
build/xa_render_all.aln: $(RENDER_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_render_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(RENDER_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-render: build/xa_render_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

# alien-fuzz is split across tools/fuzz/*.aln shards plus the tools/xa_fuzz.aln driver. They are concatenated in
# FUZZ_MODULES order, with one newline between shards, into the gitignored build/xa_fuzz_all.aln.
build/xa_fuzz_all.aln: $(FUZZ_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_fuzz_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(FUZZ_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-fuzz: build/xa_fuzz_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

build/xa_ir_verify_all.aln: $(IR_VERIFY_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_ir_verify_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(IR_VERIFY_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-ir-verify: build/xa_ir_verify_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

# alien-fmt is split across tools/fmt/*.aln shards plus the tools/xa_fmt.aln driver (last: every macro a shard uses is
# defined above it). They are concatenated in FMT_MODULES order, with one newline between shards, into the gitignored
# build/xa_fmt_all.aln, which is the first prerequisite so the tool cache key covers all shards.
build/xa_fmt_all.aln: $(FMT_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_fmt_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(FMT_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-fmt: build/xa_fmt_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

# alien-run is split across tools/run/*.aln shards plus the tools/xa_run.aln driver (last: every macro a shard uses is
# defined above it). They are concatenated in RUN_MODULES order, with one newline between shards, into the gitignored
# build/xa_run_all.aln, which is the first prerequisite so the tool cache key covers all shards.
build/xa_run_all.aln: $(RUN_MODULES) Makefile | build
	@set -eu; tmp=$$(mktemp build/.xa_run_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(RUN_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

build/alien-run: build/xa_run_all.aln $(compiler-prereq) | build
	@$(call compile-native-tool,xa-compile-air-m4b-elf-packed)

# The CLI resolves the sibling manifest import for both native and direct script runs.
RUNNER_SRCS := tools/xa_run_tests.aln tools/xa_run_tests_lib.aln \
	lib/str.aln lib/cli.aln lib/sh.aln lib/testkit.aln
build/alien-runner: $(RUNNER_SRCS) build/alien $(compiler-prereq) | build
	@$(call cached-tool,alien-runner,$(RUNNER_SRCS) build/alien,\
		CC="$(if $(DARWIN_HOST),$(DARWIN_CC),$(CC))" build/alien --lib-dir lib --compiler "$(COMPILER)" --file tools/xa_run_tests.aln --bin "$$staging/tool")

# Use the normal import resolver and include the CLI's transitive library inputs in the cache key.
MVC_CLI_SRCS := tools/mvc/alien_mvc.aln lib/result.aln lib/sh.aln lib/str.aln \
	lib/mvc/schema.aln lib/mvc/core.aln lib/mvc/changeset.aln lib/db/types.aln \
	lib/json.aln lib/json_scan.aln lib/regex.aln lib/regex_syntax.aln lib/regex_dfa.aln \
	lib/touch/fe_builtins.aln lib/touch/fe_sexpr.aln lib/touch/codec.aln lib/touch/proto_ids.aln
build/alien-mvc: $(MVC_CLI_SRCS) build/alien $(compiler-prereq) Makefile | build
	@$(call cached-tool,alien-mvc,$(MVC_CLI_SRCS) build/alien Makefile,\
		CC="$(if $(DARWIN_HOST),$(DARWIN_CC),$(CC))" build/alien --lib-dir lib --compiler "$(COMPILER)" -O2 --file "$<" --bin "$$staging/tool")

# Native compiled AlienOS boot/package release tool (promoted from tools/scripts/alien-pkg.aln).
PKG_CLI_SRCS := tools/scripts/alien-pkg.aln tools/scripts/alien_pkg_m5.aln lib/str.aln lib/sh.aln lib/result.aln \
	lib/argon2.aln lib/crypto.aln lib/crypto_safe.aln lib/crypto_aes_ct.aln lib/crypto_hash.aln \
	lib/crypto_field25519.aln lib/crypto_scalar25519.aln lib/crypto_sha3.aln lib/crypto_ecc_vm.aln \
	lib/crypto_hpke.aln lib/crypto_mldsa.aln lib/crypto_mldsa_ntt.aln lib/crypto_mlkem.aln lib/crypto_mlkem_ntt.aln \
	lib/os_sys.aln lib/os_access.aln lib/os_access_profiles.aln lib/os_access_cert.aln \
	lib/os_boot_access.aln lib/os_boot_sm.aln lib/os_boot_m5_sm.aln lib/os_boot_codec.aln lib/os_boot_blob.aln \
	lib/os_boot_sig.aln lib/os_boot_kdf.aln lib/os_boot_ctl.aln lib/os_boot_policy.aln lib/os_boot_policy_wire.aln \
	lib/os_keystore_be.aln lib/os_keystore.aln lib/os_keystore_user.aln lib/os_pkg_install.aln lib/os_boot_ops_v2.aln
build/alien-pkg: $(PKG_CLI_SRCS) build/alien $(compiler-prereq) Makefile | build
	@$(call cached-tool,alien-pkg,$(PKG_CLI_SRCS) build/alien Makefile,\
		CC="$(if $(DARWIN_HOST),$(DARWIN_CC),$(CC))" build/alien --shake --lib-dir lib --compiler "$(COMPILER)" -O2 --file "$<" --bin "$$staging/tool")

# Keep the generation rule available to native and cold bootstrap builds.
# An explicit assembly request also checks a newer, independently edited aggregate.
ifneq ($(filter assemble,$(MAKECMDGOALS)),)
.PHONY: force-assemble
src/xa_compiler_all.aln: force-assemble
endif
src/xa_compiler_all.aln: $(COMPILER_MODULES) Makefile
	@set -eu; tmp=$$(mktemp src/.xa_compiler_all.XXXXXX); \
	trap 'rm -f -- "$$tmp"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	first=1; for module in $(COMPILER_MODULES); do \
		if [ "$$first" = 0 ]; then printf '\n'; fi; \
		cat -- "$$module"; first=0; \
	done > "$$tmp"; \
	if [ "$$(tail -c 1 "$$tmp" | wc -l)" -eq 0 ]; then printf '\n' >> "$$tmp"; fi; \
	chmod 644 "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f -- "$$tmp" "$@"; fi

assemble: src/xa_compiler_all.aln

# Regenerate (or --check) the x86-64 runtime template shards in src/xa_air_rt_x64_tmpl_*.aln with the LIVE backend
# (tests/run_air_m4b_gen_templates.aln: strict BEGIN/END markers per shard, everything outside the regions kept, and
# only the shards whose bytes changed rewritten). Run it after any change to the portable runtime, the AIR pipeline or
# the x86-64 backend; tests/run_air_m4b_selftest.aln fails while stale.
# air-m4b-templates / air-m4b-templates-check are aliases. A regeneration is also published to the shared derived
# cache, keyed by the Makefile, the compiler, build/alien, build/alien-run, the generator sources, every compiler module
# that is not a shard, and each shard's hand-written text outside its BEGIN/END GENERATED region (the generator rebuilds
# every region, so a stale or other-branch region still hits). The same regeneration in another worktree or after a
# branch switch is then installed in milliseconds. A shard without exactly one ordered marker pair bypasses the cache
# (fail closed: a partial key could restore stale shards over hand-written edits). The shards are cached and installed
# as one all-or-nothing set; NO_CACHE=1 always re-runs the generator and templates-check never consults the cache.
.PHONY: templates templates-check air-m4b-templates air-m4b-templates-check
templates: assemble | build/alien-run
	@set -eu; $(DERIVED_SH); dtmp=""; s1=""; s2=""; stage=""; \
	trap '[ -z "$$dtmp" ] || rm -f -- "$$dtmp"; [ -z "$$s1" ] || rm -f -- "$$s1"; [ -z "$$s2" ] || rm -f -- "$$s2"; [ -z "$$stage" ] || rm -rf -- "$$stage"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	cdir=$$(derived_dir templates); key=""; hit=0; keysrc=""; shard_key=""; \
	tmpl_markers_ok() { for m in $(TMPL_SHARDS); do \
		name=$${m#src/xa_air_rt_x64_tmpl_}; name=$${name%.aln}; \
		awk -v b=";; BEGIN GENERATED AIR-M4B RUNTIME $$name" -v e=";; END GENERATED AIR-M4B RUNTIME $$name" \
		    '$$0 == b { nb++; lb = NR } $$0 == e { ne++; le = NR } END { exit !(nb == 1 && ne == 1 && lb < le) }' "$$m" 2>/dev/null || { \
			echo "[CACHE] $$m is unreadable or lacks exactly one ordered BEGIN/END GENERATED marker pair; bypassing the shared derived cache" >&2; \
			return 1; }; \
	done; }; \
	if [ -n "$$cdir" ] && [ -x "$(COMPILER)" ] && [ -x build/alien ] && [ -x build/alien-run ] && tmpl_markers_ok && \
	   keysrc=$$(_hash_files Makefile "$(COMPILER)" build/alien build/alien-run $(TMPL_GEN_SRCS) $(TMPL_NON_SHARD_MODULES) 2>/dev/null) && \
	   shard_key=$$(for m in $(TMPL_SHARDS); do \
	       name=$${m#src/xa_air_rt_x64_tmpl_}; name=$${name%.aln}; \
	       awk -v b=";; BEGIN GENERATED AIR-M4B RUNTIME $$name" -v e=";; END GENERATED AIR-M4B RUNTIME $$name" \
	           '$$0 == b { inside = 1; print; next } $$0 == e { inside = 0; print; next } !inside { print }' "$$m"; \
	       printf '\0%s\0\n' "$$m"; \
	   done | _sha256) && key=$$(printf 'templates-v5\n%s\n%s\n' "$$keysrc" "$$shard_key" | _sha256); then \
		stage=$$(mktemp -d src/.tmplstage.XXXXXX); \
		hit=1; \
		for m in $(TMPL_SHARDS); do \
			b=$${m##*/}; \
			derived_fetch "$$cdir/$$key.$$b" "$$stage/$$b" "$$stage/.tmp.XXXXXX" || { hit=0; break; }; \
		done; \
		if [ "$$hit" = 1 ]; then \
			for m in $(TMPL_SHARDS); do \
				b=$${m##*/}; \
				if ! cmp -s "$$stage/$$b" "$$m"; then mv -f -- "$$stage/$$b" "$$m"; fi; \
			done; \
			echo "[CACHE HIT] $(words $(TMPL_SHARDS)) x86-64 template shards from $$cdir (restored from the shared derived cache; use NO_CACHE=1 to re-run the generator)"; \
		fi; \
		rm -rf -- "$$stage"; stage=""; \
	fi; \
	if [ "$$hit" = 0 ]; then \
		$(SCRIPT_CACHE_SH); \
		PATH="$(TOOL_PATH)" COMPILER="$(COMPILER)" ./tests/run_air_m4b_gen_templates.aln; \
		if [ -n "$$key" ]; then \
			for m in $(TMPL_SHARDS); do b=$${m##*/}; derived_store "$$m" "$$cdir/$$key.$$b" || true; done; \
			derived_trim "$$cdir" 28; \
		fi; \
	fi
	@$(MAKE) assemble

templates-check: assemble | build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" COMPILER="$(COMPILER)" ./tests/run_air_m4b_gen_templates.aln --check

air-m4b-templates: templates

air-m4b-templates-check: templates-check

# Dependency preflight: compiled programs and the compiler need only the Linux kernel; the dev tooling (XAO cache, test
# runner) also assumes a POSIX sh + coreutils/findutils (sh, find, stat, mkdir, touch, mktemp, timeout, sha256sum, realpath,
# id, getent, cat/grep/sed/awk/sort). Exceptions: cold bootstrap needs cc; make verify needs lean (zero python3). as/ld/objdump,
# python3, node, gcc, rustc/cargo, lean and make are OPTIONAL; checks needing a missing tool print
# "[SKIP] <check>: <tool> not found" (never PASS). `make` itself is optional too: on hosts
# without it run `build/alien-runner [-j N] [deps|test|examples|verify|all|fuzz]` (zero-libc native Alien).
deps: build/alien-runner
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-runner deps

# Run the full verification suite + proof-carrying E-Graph, renderer, fuzzer & Lean 4 self-test
# (the Lean self-test always runs; its live-kernel checks print [SKIP] when lean is missing)
# deps preflight runs inside alien-runner after `all` (no `make -j` race between deps and all)
test: all $(SELFTEST_COMPILER_DEP)
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/gen-w7-vectors.aln --check
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" CC="$(CC)" MAKE="$(MAKE)" build/alien-runner test

# Opt-in multi-target smoke gate. Each script reports missing optional host tools as SKIP.
ifdef DARWIN_HOST
# On a macOS Apple Silicon host: the native host checks, then the Apple Phase 2B suite with --no-skip against the real
# SDK (SDKROOT defaults to `xcrun --show-sdk-path`).
test-mt: build/alien-compiler build/alien build/alien-run build/alien-link build/alien-test build/xa_eval_all.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/macos_host_test.aln --no-skip
	@set -eu; $(SCRIPT_CACHE_SH); if [ -z "$${SDKROOT:-}" ]; then SDKROOT=$$(xcrun --show-sdk-path 2>/dev/null || true); export SDKROOT; fi; \
	PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/multi_target/phase2b_apple_test.aln --no-skip
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/acr_lib_mobile_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/multi_target/xcframework_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/p9_mt_a64_android_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/p10_mt_apple_android_ml_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/p11_mt_gpu_fp16_wasm_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/p12_wasm32_opt_w2_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/wasm_embedded_example_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/embedded_maturity_security_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/freestanding_lib_and_air_opt_test.aln

# Cold bootstrap includes an uncached byte-for-byte Stage-2/Stage-3 Mach-O object comparison, so the full alien-test
# run (which includes Phase 0) passes --skip-bootstrap.
.PHONY: test-darwin-full
test-darwin-full:
	@for t in "$(CC)" "$(DARWIN_CC)" cmp shasum; do \
		command -v "$$t" >/dev/null || { echo "test-darwin-full: $$t not found" >&2; exit 1; }; done
	$(MAKE) bootstrap
	$(MAKE) render-src
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-test --skip-bootstrap
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/p10_mt_apple_android_ml_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" $(TIMEOUT_120) build/alien-run --lib-dir lib tests/multi_target/p11_mt_gpu_fp16_wasm_test.aln
else
test-mt: build/alien-compiler $(SELFTEST_COMPILER_DEP) build/alien build/alien-run build/alien-eval build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tools/scripts/mt-swarm.aln selftest
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/mt_fuzz_oracle.aln --seed 42 --iters 2
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/win64_simd_spill_r16_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 180 build/alien-run --lib-dir lib tests/multi_target/p4_win64_quotes_dwarf_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/ffi_polish_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/ffi_zerocopy_buf_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/rt_buf_simd_fastpath_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/rt_str_bytes_simd_p5_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/rt_p6_simd_fastpath_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/rt_p7_simd_fastpath_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/rt_p8_simd_fastpath_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/rt_p9_simd_fastpath_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/exportc_strict_sentinel_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/lib_cpu_features_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/lib_t0_gs_fastpath_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/tier0_cabi_fast_entry_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/leaf_switch_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/leaf_iv_a64_spill_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/leaf_large_cap_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/leaf_cross_target_parity_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/leaf_stack15_promo_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/obj_quoted_bignum_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/mobile_wasm_audit_pins_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/p8_a64_parity_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/r16_loop_pwf_bce_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/r16_slp_multistore_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/irv_file_imports_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/irv_regress_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/p9_mt_a64_android_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/p9_a64_opt_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/p10_a64_codegen_w2_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/p10_mt_apple_android_ml_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/p11_mt_gpu_fp16_wasm_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/p12_wasm32_opt_w2_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/wasm_embedded_example_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/embedded_maturity_security_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 120 build/alien-run --lib-dir lib tests/multi_target/freestanding_lib_and_air_opt_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 300 build/alien-run --lib-dir lib tests/multi_target/acr_lib_mobile_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" timeout 180 build/alien-run --lib-dir lib tests/multi_target/compiler_concat_test.aln
endif

# Optional Alien-ML runtime. Vulkan is loaded at run time; no Vulkan SDK or -lvulkan is needed.
ML_RT_DIR := ext/ml
ML_RT_BUILD := $(ML_RT_DIR)/build
ML_VULKAN_SRCS := $(ML_RT_DIR)/rt_vulkan_dispatch.c $(ML_RT_DIR)/rt_vulkan_ops.c
ML_RT_HEADERS := $(wildcard $(ML_RT_DIR)/*.h)
ML_RT_CFLAGS ?= -O2
ML_RT_FLAGS := -std=c11 $(ML_RT_CFLAGS) -ffp-contract=off -fno-fast-math -Wall -Wextra -Werror -DALIEN_ML_WITH_VULKAN
ML_RT_LIBS := -pthread -ldl -lm
ML_RT_SHARED := -shared
# Build-time PTX packing (tools/scripts/pack-ptx.aln, docs/cli-and-tooling.md): the runtime is compiled from a
# generated overlay of ext/ml in which every large embedded PTX literal is an LZMA blob, decoded per module at load
# time by ext/ml/rt_ptx_codec.h (shrinks alien-ml-rt / libalien_ml_rt.so about 4.6x). ML_RT_PACK_PTX=0 builds the
# unpacked sources directly.
ML_RT_PACK_PTX ?= 1
ML_PTXZ_DIR := $(ML_RT_BUILD)/ptx_z
ML_PTXZ_STAMP := $(ML_PTXZ_DIR)/.stamp
ifeq ($(ML_RT_PACK_PTX),1)
ML_RT_SRC_DIR := $(ML_PTXZ_DIR)
ML_RT_PACK_DEP := $(ML_PTXZ_STAMP)
ML_RT_PACK_INC := -include $(ML_RT_DIR)/rt_ptx_codec.h -DRT_PTXZ_HAVE_POOL
else
ML_RT_SRC_DIR := $(ML_RT_DIR)
ML_RT_PACK_DEP :=
ML_RT_PACK_INC :=
endif
ML_RT_VULKAN_BUILD_SRCS = $(patsubst $(ML_RT_DIR)/%,$(ML_RT_SRC_DIR)/%,$(ML_VULKAN_SRCS))
# Records ML_RT_PACK_PTX; rewritten only when it changes, so toggling it rebuilds both binaries.
ML_RT_PACK_MODE := $(ML_RT_BUILD)/.pack_mode
ML_DW_LINK = -L$(ML_RT_BUILD) -lalien_ml_rt -Wl,-rpath,'$$ORIGIN'
ifdef DARWIN_HOST
ML_RT_METAL := $(ML_RT_BUILD)/rt_metal_ops.o
ML_RT_LIBS := -framework Metal -framework Foundation
ML_RT_SHARED := -dynamiclib -install_name @rpath/libalien_ml_rt.so
ML_DW_LINK = $(ML_RT_BUILD)/libalien_ml_rt.so -Wl,-rpath,@loader_path
ML_RT_FLAGS += -arch arm64 -mmacosx-version-min=$(MACOS_MINOS)

$(ML_RT_BUILD)/rt_metal_ops.o: $(ML_RT_DIR)/rt_metal_ops.m $(ML_RT_HEADERS) Makefile
	mkdir -p $(ML_RT_BUILD)
	$(CC) $(ML_RT_FLAGS) -fPIC -fobjc-arc -c $< -o $@
endif

.PHONY: ml-runtime test-ml-vulkan test-dw-stream ptx-check alien-serve
ml-runtime: $(ML_RT_BUILD)/alien-ml-rt $(ML_RT_BUILD)/libalien_ml_rt.so

# Optional C ABI gate, built against the same shared library used by callers.
ALIEN_DW_TEST_COMPILER ?= $(CURDIR)/build/alien
test-dw-stream:
	@if ! command -v $(firstword $(CC)) >/dev/null 2>&1; then \
		printf '[SKIP] test-dw-stream: %s not found\n' '$(firstword $(CC))'; \
	else $(MAKE) $(ML_RT_BUILD)/test_rt_dw_stream && $(ML_RT_BUILD)/test_rt_dw_stream; fi
	@set -eu; \
	if ! command -v $(firstword $(CC)) >/dev/null 2>&1 || ! test -x "$(ALIEN_DW_TEST_COMPILER)"; then \
		printf '[SKIP] test-dw-stream wrappers: requires CC and a prebuilt Alien compiler\n'; \
	else \
		$(MAKE) $(ML_RT_BUILD)/test_rt_dw_ffi_fork; \
		tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
		"$(ALIEN_DW_TEST_COMPILER)" --lib-dir lib --file tests/ml/dw_stream_ffi_test.aln \
			--link-exe "$$tmp/aldw-ffi" --link-lib alien_ml_rt --link-dir "$(abspath $(ML_RT_BUILD))"; \
		printf '%s\n' "$$tmp/fixture.aldw" | \
			LD_LIBRARY_PATH="$(abspath $(ML_RT_BUILD))" DYLD_LIBRARY_PATH="$(abspath $(ML_RT_BUILD))" "$$tmp/aldw-ffi"; \
		$(ML_RT_BUILD)/test_rt_dw_ffi_fork "$$tmp/fixture.aldw"; \
	fi

$(ML_RT_BUILD)/test_rt_dw_ffi_fork: tests/ml/dw_stream_ffi_fork_test.c $(ML_RT_BUILD)/libalien_ml_rt.so
	$(CC) $(ML_RT_FLAGS) -I$(ML_RT_DIR) $< $(ML_DW_LINK) -o $@ $(ML_RT_LIBS)

$(ML_RT_BUILD)/test_rt_dw_stream: $(ML_RT_DIR)/test_rt_dw_stream.c $(ML_RT_BUILD)/libalien_ml_rt.so
	$(CC) $(ML_RT_FLAGS) -DRT_DW_TEST_LINKED $< $(ML_DW_LINK) -o $@ $(ML_RT_LIBS)

alien-serve: build/alien-serve
build/alien-serve: tools/ml/alien_serve.aln lib/ml/openai_server.aln build/alien
	build/alien --acr -O2 --lib-dir lib --file tools/ml/alien_serve.aln --out-elf $@

# Optional CUDA gate. Check shipped PTX images even when a generator is unavailable or drifts.
ptx-check: build/alien-run
	@status=0; $(SCRIPT_CACHE_SH); \
	PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/verify-ptx-repro.aln || status=1; \
	PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/audit-all-ptx-sass.aln --fail-on-spill || status=1; \
	exit $$status

test-ml-vulkan: build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/ml/m13_vulkan_ml_test.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/ml/p8_vulkan_rt_test.aln

# Preprocesses both runtime translation units with the exact build flags and packs their PTX literals into the
# overlay (tools/scripts/pack-ptx.aln writes ext/ml/build/ptx_z/*.{h,c,m} and MANIFEST.txt).
$(ML_PTXZ_STAMP): $(ML_RT_HEADERS) $(wildcard $(ML_RT_DIR)/*.c) $(wildcard $(ML_RT_DIR)/*.m) tools/scripts/pack-ptx.aln Makefile | build/alien-run
	mkdir -p $(ML_PTXZ_DIR)
	$(CC) $(ML_RT_FLAGS) -E $(ML_RT_DIR)/alien_ml_rt.c -o $(ML_PTXZ_DIR)/rt.i
	$(CC) $(ML_RT_FLAGS) -fPIC -fvisibility=hidden -E $(ML_RT_DIR)/alien_ml_rt_lib.c -o $(ML_PTXZ_DIR)/lib.i
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/pack-ptx.aln --src $(ML_RT_DIR) \
		--out $(ML_PTXZ_DIR) --pre $(ML_PTXZ_DIR)/rt.i --pre $(ML_PTXZ_DIR)/lib.i --quiet
	rm -f $(ML_PTXZ_DIR)/rt.i $(ML_PTXZ_DIR)/lib.i
	touch $@

.PHONY: ml-rt-pack-mode-force
ml-rt-pack-mode-force:

$(ML_RT_PACK_MODE): ml-rt-pack-mode-force
	@mkdir -p $(ML_RT_BUILD)
	@if [ "$$(cat $@ 2>/dev/null)" != "$(ML_RT_PACK_PTX)" ]; then printf '%s\n' '$(ML_RT_PACK_PTX)' > $@; fi

$(ML_RT_BUILD)/alien-ml-rt: $(ML_RT_DIR)/alien_ml_rt.c $(ML_VULKAN_SRCS) $(ML_RT_HEADERS) $(ML_RT_METAL) $(ML_RT_PACK_DEP) $(ML_RT_PACK_MODE) Makefile
	mkdir -p $(ML_RT_BUILD)
	$(CC) $(ML_RT_FLAGS) $(ML_RT_PACK_INC) $(ML_RT_SRC_DIR)/alien_ml_rt.c $(ML_RT_VULKAN_BUILD_SRCS) $(ML_RT_METAL) -o $@ $(ML_RT_LIBS)

$(ML_RT_BUILD)/libalien_ml_rt.so: $(ML_RT_DIR)/alien_ml_rt_lib.c $(ML_RT_DIR)/alien_ml_dlpack.c $(ML_RT_DIR)/alien_ml_rt.c $(ML_RT_DIR)/rt_dw_stream.c $(ML_VULKAN_SRCS) $(ML_RT_HEADERS) $(ML_RT_METAL) $(ML_RT_PACK_DEP) $(ML_RT_PACK_MODE) Makefile
	mkdir -p $(ML_RT_BUILD)
	$(CC) $(ML_RT_FLAGS) $(ML_RT_PACK_INC) -fPIC $(ML_RT_SHARED) -fvisibility=hidden $(ML_RT_SRC_DIR)/alien_ml_rt_lib.c $(ML_RT_VULKAN_BUILD_SRCS) $(ML_RT_METAL) -o $@ $(ML_RT_LIBS)

# Run only the lib suites (also part of `make test` via alien-runner): json/path/jsonl/sse/jsonrpc, fs_safe,
# str/sjson/cli (+ raising paths) and sh/bench/testkit across -O1/-O2/GC64K/air-m4b, plus Lean extraction of path
PKG_TEST_JOBS ?= 16
test-lib: build/alien-compiler build/alien build/alien-run build/alien-eval build/alien-air-eval
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_pkg_test.aln --jobs $(PKG_TEST_JOBS) $(PKG_TEST_ARGS) all
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/run_alienhal_platform_test.aln

# Fast library tier (-O2 + -O2 GC64K across PKG_TEST_JOBS workers; omits -O1 duplicates & QEMU aarch64).
test-lib-fast: build/alien-compiler build/alien build/alien-run build/alien-eval build/alien-air-eval
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_pkg_test.aln --fast --jobs $(PKG_TEST_JOBS) $(PKG_TEST_ARGS) all
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/run_alienhal_platform_test.aln

# Run AlienWeb regressions. Use WEB_TEST_ARGS='--full -j 4' to include the long fuzz and DST suites.
test-web: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/web/run_web_tests.aln $(WEB_TEST_ARGS)

# Run pure AlienMVC runtime, macro, wasm32 and incremental-compilation regressions.
MVC_TEST_JOBS ?= 16
test-mvc: build/alien-compiler build/alien build/alien-run build/alien-link build/alien-mvc
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/mvc/run_mvc_tests.aln --jobs $(MVC_TEST_JOBS) $(MVC_TEST_ARGS)

# Fast AlienMVC tier (-O2 suites + negative/wasm/integration in parallel; omits -O1 duplicates & QEMU aarch64).
test-mvc-fast: build/alien-compiler build/alien build/alien-run build/alien-link build/alien-mvc
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/mvc/run_mvc_tests.aln --fast --jobs $(MVC_TEST_JOBS) $(MVC_TEST_ARGS)

# Run all AlienDB test suites in parallel (override DB_TEST_JOBS=N).
DB_TEST_JOBS ?= 16
test-db: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/db/run_all_db_tests.aln --jobs $(DB_TEST_JOBS)

# Run the AlienDB Mobile pure-engine suites in tests/db_mobile/ (docs/ALIEN-DB-MOBILE-DESIGN.md). DB_MOBILE_TEST_JOBS must
# be one integer in 1..16, so the setting can never carry other runner options (such as --filter) into make check.
DB_MOBILE_TEST_JOBS ?= 8
DB_MOBILE_JOB_VALUES := 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16
DB_MOBILE_JOBS_GUARD = $(if $(filter-out 1,$(words $(DB_MOBILE_TEST_JOBS)))$(filter-out $(DB_MOBILE_JOB_VALUES),$(DB_MOBILE_TEST_JOBS)),$(error DB_MOBILE_TEST_JOBS must be one integer in 1..16))
# Fail fast: a bad value stops make check before any prerequisite runs.
ifneq ($(filter check test-db-mobile,$(MAKECMDGOALS)),)
$(DB_MOBILE_JOBS_GUARD)
endif
test-db-mobile: build/alien-compiler build/alien build/alien-run
	$(DB_MOBILE_JOBS_GUARD)
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/db_mobile/run_db_mobile_tests.aln --jobs $(strip $(DB_MOBILE_TEST_JOBS))

# Run the audio_rt suites and Lean gate in tests/audio_rt/ (docs/ALIEN-AUDIO-DSP-DESIGN.md). Without lean the
# Lean proofs are skipped with a [SKIP] line; make verify-audio-rt fails closed instead.
AUDIO_RT_TEST_JOBS ?= 4
test-audio-rt: build/alien-compiler build/alien build/alien-run build/alien-lean
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/audio_rt/run_audio_rt_tests.aln --jobs $(AUDIO_RT_TEST_JOBS)

# Verify the audio_rt Lean 4 gate (docs/ALIEN-AUDIO-DSP-DESIGN.md section 6.4): the generated
# bench/verify/audio_rt/AdspCertificates.lean must equal the audio_rt.cert rendering of
# bench/verify/audio_rt/AdspModel.lean.in byte for byte, bench/verify/audio_rt/AdspHelpers.lean must match
# the fresh alien-lean extraction of lib/audio_rt/voice_alloc.aln, and AdspCertificates.lean, AdspHelpers.lean,
# AdspWave345.lean, AdspPhase2.lean, and AdspPhase3.lean must all pass run_verify.aln --verify-acr-file (0 sorry, every theorem
# axiom-audited, exact Lean 4.36.0) with negative tests. FAILS, exit 1, if lean is missing.
verify-audio-rt: build/alien-compiler build/alien build/alien-run build/alien-lean
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	test -f bench/verify/audio_rt/AdspCertificates.lean; \
	test -f bench/verify/audio_rt/AdspHelpers.lean; \
	test -f bench/verify/audio_rt/AdspWave345.lean; \
	test -f bench/verify/audio_rt/AdspPhase2.lean; \
	test -f bench/verify/audio_rt/AdspPhase3.lean; \
	build/alien-run --lib-dir lib tests/audio_rt/run_audio_rt_tests.aln --lean-only --require-lean

# Run AlienDW warehouse regression suite.
test-dw: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_pkg_test.aln dw

# Run AlienTouch consolidated mobile/Wasm/AOT test suite.
test-touch: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; TD=$$(mktemp -d); trap 'rm -rf "$$TD"' EXIT; trap 'exit 1' HUP INT TERM; build/alien-run --lib-dir lib tests/touch/run_touch_tests.aln "$$TD"

# Run AlienTouch native Swift 6 + Kotlin/Compose codegen 4-engine parity and eject gate.
test-touch-native-codegen: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; TD=$$(mktemp -d); trap 'rm -rf "$$TD"' EXIT; trap 'exit 1' HUP INT TERM; build/alien-run --lib-dir lib tests/touch/test_native_codegen_parity.aln "$$TD"

# Run the mobile media suite: golden vectors, PNG and VP8L presubmit fuzz tiers, extraction freshness, and the wasm32 build check
# (fast tier by default; MEDIA_TIER=full runs the 100,000-mutant tier and adds -O1, -O1 GC64K, and AArch64 under qemu-aarch64).
test-media: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; TD=$$(mktemp -d); trap 'rm -rf "$$TD"' EXIT; trap 'exit 1' HUP INT TERM; WFLAG="--require-wasm-rt"; [ "$${MEDIA_WASM_OPT:-0}" = "1" ] && WFLAG=""; build/alien-run --lib-dir lib tests/media/run_media_tests.aln $$WFLAG "$$TD"

# Run the mobile media benchmark: pinned C arms, parity, and timed rounds (MEDIA_BENCH_DIR, MEDIA_BENCH_ROUNDS,
# MEDIA_BENCH_CPU; see bench/media/README.md for the oracle job and chart regeneration).
bench-media: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; TD=$${MEDIA_BENCH_DIR:-$$(mktemp -d)}; build/alien-run --lib-dir lib bench/media/run.aln "$$TD" $${MEDIA_BENCH_ROUNDS:-3} $${MEDIA_BENCH_CPU:-4}

# Run AlienBrowser security, corpus, fuzz, and regression test suite.
test-browser: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/browser/run_browser_tests.aln

# Run AlienGames SDK v0.1, Saucer Breaker, schema-hash drift, static site build, and Wasm32 E2E tests.
test-game: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/game/run_game_tests.aln
	@set -eu; cc -std=c11 -Wall -Wextra -Werror -O2 -Itests/game/mock_jni -Iext/game/native ext/game/android/jni/alien_game_jni.c ext/game/android/jni/alien_game_gles3.c tests/game/test_android_jni_lifecycle.c -lm -o /tmp/test_android_jni_lifecycle_$$$$ && /tmp/test_android_jni_lifecycle_$$$$ && rm -f /tmp/test_android_jni_lifecycle_$$$$

# Build the zero-server AlienGames Wasm32 showcase static site into build/games-site/.
games-site: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/build-games-site.aln

# Run Alien-ML CPU fast regression suites in parallel (m0,m1a,m1b,m2b,m3a,m3b,m4; pass ML_TEST_ARGS=--full for m2a+m8),
# then the m15 model auto-detector + alien-ml-rt size ratchet suite and the ratchet itself (`--check`).
ML_TEST_JOBS ?= 8
test-ml-cpu: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/ml/run_ml_tests.aln --fast --jobs $(ML_TEST_JOBS) $(ML_TEST_ARGS) cpu
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	out=$$(build/alien --lib-dir lib -O1 --file tests/ml/m15_model_detect_and_size_test.aln --run main 2>&1) || { printf '%s\n' "$$out"; exit 1; }; \
	printf '%s\n' "$$out" | grep -v '^\[PASS\]' || true; \
	printf '%s\n' "$$out" | grep -q '^M15_MODEL_DETECT_AND_SIZE_PASSED$$' || { echo "ERROR: m15 model detect & size suite failed" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tools/scripts/check-ml-rt-size.aln --check $(if $(filter 1,$(ML_RT_PACK_PTX)),--require-packed)

# Alien-ML mobile runtime (ml_mobile, docs/ALIEN-ML-MOBILE-DESIGN.md): the AMPK executor's C11 objects for
# the host. -fno-lto keeps the FP-environment boundary of Section 5.1 a real call boundary, and every unit
# builds with contraction and fast math off (mandatory: Clang's -ffp-contract=fast
# overrides the in-file pragmas); the FP-environment unit adds -frounding-math, which wasm32 rejects. AArch64
# hosts pin baseline ARMv8-A, and ARMv8.2-A plus DotProd for the DotProd tier unit only; Apple clang also needs
# -mcpu=generic because its driver keeps the Apple CPU, with DotProd, when only -march is given (Section 7.1).
MLM_DIR := ext/ml_mobile
MLM_BUILD := build/ml_mobile
MLM_ISA :=
MLM_ISA_DOTPROD :=
MLM_ISA_I8MM :=
ifeq ($(HOST_ARCH),aarch64)
MLM_ISA := -march=armv8-a -mno-outline-atomics
MLM_ISA_DOTPROD := -march=armv8.2-a+dotprod -mno-outline-atomics
MLM_ISA_I8MM := -march=armv8.2-a+dotprod+i8mm -mno-outline-atomics
endif
ifeq ($(HOST_ARCH),arm64)
MLM_ISA := -mcpu=generic -march=armv8-a
MLM_ISA_DOTPROD := -mcpu=generic -march=armv8.2-a+dotprod
MLM_ISA_I8MM := -mcpu=generic -march=armv8.2-a+dotprod+i8mm
endif
MLM_CFLAGS := -std=c11 -O2 -ffp-contract=off -fno-fast-math -fno-lto -Wall -Wextra -Werror
MLM_UNITS := ampk_tier_neon ampk_tier_wasm ampk_tier_wasm_relaxed ampk_ops_text ampk_ops_full_attn ampk_ops_speech ampk_ops_vision
# The cold scalar/dispatch, validation, open, pool, state, sampler, tokenizer and Whisper units, built for size (Section 7.1).
MLM_COLD_UNITS := ampk_tier_scalar ampk_tiers ampk_cpu ampk_validate ampk_plan ampk_plan_ops ampk_run ampk_sample ampk_tok ampk_pool ampk_open ampk_ffi ampk_wasm ampk_wasi ampk_metal_meta ampk_whisper
MLM_COLD_FLAGS := -Oz
MLM_TEST_JOBS ?= 4
MLM_TEST_ARGS ?= --full
.PHONY: ml-mobile-runtime test-ml-mobile verify-ml-mobile
ml-mobile-runtime: $(MLM_BUILD)/libampk.a

$(MLM_BUILD)/libampk.a: $(MLM_UNITS:%=$(MLM_DIR)/%.c) $(MLM_COLD_UNITS:%=$(MLM_DIR)/%.c) $(MLM_DIR)/ampk_tier_dotprod.c $(MLM_DIR)/ampk_tier_i8mm.c $(MLM_DIR)/ampk_fenv.c $(wildcard $(MLM_DIR)/*.h) Makefile
	mkdir -p $(MLM_BUILD)
	for u in $(MLM_UNITS); do $(CC) $(MLM_CFLAGS) $(MLM_ISA) -I$(MLM_DIR) -c $(MLM_DIR)/$$u.c -o $(MLM_BUILD)/$$u.o || exit 1; done
	COLD_F="$(MLM_COLD_FLAGS)"; echo 'int x;' | $(CC) -x c $$COLD_F -c - -o /dev/null 2>/dev/null || COLD_F=-Os; for u in $(MLM_COLD_UNITS); do $(CC) $(MLM_CFLAGS) $$COLD_F $(MLM_ISA) -DAMPK_SPEECH_STRONG=1 -DAMPK_VISION_STRONG=1 -I$(MLM_DIR) -c $(MLM_DIR)/$$u.c -o $(MLM_BUILD)/$$u.o || exit 1; done
	$(CC) $(MLM_CFLAGS) $(MLM_ISA_DOTPROD) -I$(MLM_DIR) -c $(MLM_DIR)/ampk_tier_dotprod.c -o $(MLM_BUILD)/ampk_tier_dotprod.o
	$(CC) $(MLM_CFLAGS) $(MLM_ISA_I8MM) -I$(MLM_DIR) -c $(MLM_DIR)/ampk_tier_i8mm.c -o $(MLM_BUILD)/ampk_tier_i8mm.o
	$(CC) $(MLM_CFLAGS) $(MLM_ISA) -frounding-math -I$(MLM_DIR) -c $(MLM_DIR)/ampk_fenv.c -o $(MLM_BUILD)/ampk_fenv.o
	rm -f $@
	$(AR) rcs $@ $(MLM_UNITS:%=$(MLM_BUILD)/%.o) $(MLM_COLD_UNITS:%=$(MLM_BUILD)/%.o) $(MLM_BUILD)/ampk_tier_dotprod.o $(MLM_BUILD)/ampk_tier_i8mm.o $(MLM_BUILD)/ampk_fenv.o

# Run the Alien-ML mobile (ml_mobile) domain gate: every suite of tests/ml_mobile/manifest.txt in parallel
# (manifest, strict pure builds, alien-fmt, size caps, bit-exact kernels, build audits, container). MLM_TEST_ARGS=--fast
# builds -O2 only. AArch64 runs need qemu-aarch64 and ld.lld (or LLD=path), wasm32 runs wasm-ld (or WASM_LD),
# and the AArch64 decoded-object canaries llvm-objdump (or LLVM_OBJDUMP) on non-AArch64 hosts.
test-ml-mobile: build/alien-compiler build/alien build/alien-run build/alien-fmt
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; TD=$$(mktemp -d); trap 'rm -rf "$$TD"' EXIT; trap 'exit 1' HUP INT TERM; build/alien-run --lib-dir lib tests/ml_mobile/run_ml_mobile_tests.aln $(MLM_TEST_ARGS) --jobs $(MLM_TEST_JOBS) "$$TD"

# Run the Lean 4 formal-verification gate for ml_mobile (docs/ALIEN-ML-MOBILE-DESIGN.md, Section 10.1 & Appendix B):
# checks pinned Lean 4.36.0 version + commit, byte-exact alien-lean extraction freshness on single-read snapshots,
# run_verify.aln --verify-acr-file (0 sorry, standard axioms only, public theorem count equality), kernel-elaborated
# SHA-256 obligation closures for all 35 obligations, and 16 self-tests. Fails closed (exit 1) if lean is missing.
verify-ml-mobile: build/alien-compiler build/alien build/alien-run build/alien-lean
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib bench/verify/ml_mobile/check_manifest.aln \
	  bench/verify/ml_mobile/MlMobileQuantContracts.lean \
	  bench/verify/ml_mobile/MlMobileLayoutContracts.lean \
	  bench/verify/ml_mobile/MlMobilePlanContracts.lean \
	  bench/verify/ml_mobile/MlMobileQuantProofs.lean \
	  bench/verify/ml_mobile/MlMobileLayoutProofs.lean \
	  bench/verify/ml_mobile/MlMobilePlanProofs.lean

# Run C11 sanitizer gate (-Wall -Wextra -Werror + ASan+UBSan, trapping UBSan, and Valgrind on stage0_vm.c, AlienTouch core & ml_mobile units).
SAN_STRICT_FLAG ?=
test-sanitizers: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/run_sanitizers_test.aln $(SAN_STRICT_FLAG)

# Run the opt-in ACR (Alien Concurrent Runtime) x86-64 test, fairness ablation, parity & scale suite.
# Override ACR_STRICT_FLAG=--strict to also fail on optional host-tool sub-check skips (e.g. gdb, OpenSSL 3.5+).
ACR_STRICT_FLAG ?= --strict-stages
test-acr: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/acr/run-acr-tests.aln $(ACR_STRICT_FLAG)
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/acr/t_perf_acr_compile.aln

# Verify all Lean 4 formal proofs for ACR runtime protocols, Raft safety, and CRDT convergence (0 sorry/axiom)
# `run_verify.aln --verify-acr-file` runs the static proof gate on each ACR proof file (forbidden tokens,
# import/attribute/set_option allowlists, no macros), then `lean -DwarningAsError=true`, which must exit 0.
# Every public theorem across all 18 files is axiom-audited with `#print axioms` (inline or appended by the gate),
# and Lean must print exactly those axiom reports, with only propext/Classical.choice/Quot.sound and no other line.
VERIFY_JOBS ?= 16
verify-acr: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	for req in A64PreemptSafe AcrProtocols AdaptiveNurseryEpollH3Safety ChaseLevDequeSafety CrdtSec DirectHandoff DirtyIoOffloadSafety GcSemiSpaceSafety PreemptSafe QuicH2Safety RaftSafety RaftWalMembershipSafety SessionSafety SlabDetachment TemplateDeltaLaneSafety TreeShakePoolSafety UringPbufSafety UringSendZcSafety; do \
		[ -f "bench/verify/acr/$$req.lean" ] || { echo "ERROR: missing bench/verify/acr/$$req.lean" >&2; exit 1; }; \
	done; \
	ls bench/verify/acr/*.lean >/dev/null 2>&1 || { echo "ERROR: no bench/verify/acr/*.lean files found" >&2; exit 1; }; \
	build/alien-run --lib-dir lib --build-only bench/verify/run_verify.aln >/dev/null; \
	printf '%s\n' bench/verify/acr/*.lean | xargs -d '\n' -P "$(VERIFY_JOBS)" -I{} sh -c 'echo "[verify-acr] $$1"; ./bench/verify/run_verify.aln --verify-acr-file "$$1" || { echo "ERROR: proof gate rejected $$1" >&2; exit 255; }' _ {}

# Verify the six Init-only AlienMVC safety models with the same proof gate as verify-acr and verify-ml, and the
# extracted privacy chain: AlienPicPrivacyCert.lean is re-emitted from alienpic_privacy.aln by a driver built from a
# private temp snapshot (nothing is written into the source tree) and must match byte for byte; then
# `run_verify.aln --verify-acr-file` on it re-extracts PrivacyPolicyExtracted.lean from lib/privacy/policy.aln (any
# stale byte fails), and runs the full static gate, `lean -DwarningAsError=true` and a 1-to-1 `#print axioms` audit
# of every public theorem on all three files (PrivacyPolicyExtracted, PrivacySafety, AlienPicPrivacyCert).
verify-mvc: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib --build-only bench/verify/run_verify.aln >/dev/null; \
	PV_TMP=$$(mktemp -d); MVC_PID=""; \
	trap 'if [ -n "$$MVC_PID" ]; then kill "$$MVC_PID" 2>/dev/null || true; wait "$$MVC_PID" 2>/dev/null || true; fi; rm -rf "$$PV_TMP"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/mvc/AlienMvcSafety.lean > "$$PV_TMP/mvc.log" 2>&1 & MVC_PID=$$!; \
	cp examples/alienpic/mvc/alienpic_privacy.aln examples/alienpic/mvc/alienpic_schema.aln examples/alienpic/mvc/alienpic_store.aln "$$PV_TMP/"; \
	printf '(import result :as res)\n(import alienpic_privacy :as apriv)\n(def main () -> i64 (!io !fs)\n  (match (apriv/ap-emit-privacy-lean-cert) ((res/Err e) (progn (print-err e) 1)) ((res/Ok s) (progn (write-file "%s/AlienPicPrivacyCert.lean" s) 0))))\n' "$$PV_TMP" > "$$PV_TMP/emit_cert.aln"; \
	./build/alien --file "$$PV_TMP/emit_cert.aln" --lib-dir lib --out-elf "$$PV_TMP/emit_cert" >/dev/null; \
	"$$PV_TMP/emit_cert" --call main >/dev/null; \
	cmp -s "$$PV_TMP/AlienPicPrivacyCert.lean" bench/verify/privacy/AlienPicPrivacyCert.lean || { echo "ERROR: bench/verify/privacy/AlienPicPrivacyCert.lean is stale vs alienpic_privacy.aln" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/privacy/AlienPicPrivacyCert.lean; \
	MVC_RC=0; wait "$$MVC_PID" || MVC_RC=$$?; MVC_PID=""; cat "$$PV_TMP/mvc.log"; \
	[ "$$MVC_RC" = 0 ] || { echo "ERROR: proof gate rejected bench/verify/mvc/AlienMvcSafety.lean" >&2; exit 1; }; \
	echo "[OK] Privacy extracted chain: PrivacyPolicyExtracted.lean (fresh) + PrivacySafety.lean + AlienPicPrivacyCert.lean (fresh), all public theorems axiom-audited, lean exit 0"

# Verify the seven Init-only AlienWeb + AlienMVC Wave 6 safety models (W6-M1..W6-M7, docs/ALIEN-WEB-WAVE6-DESIGN.md
# §6.2) with the same proof gate: static scan, the in-file `#print axioms` audit of every public theorem, the Wave 6
# headline-obligation manifest in run_verify.aln, then `lean -DwarningAsError=true`. FAILS, exit 1, if lean is missing.
verify-wave6: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/web/AlienWebWave6Safety.lean ] || { echo "ERROR: missing bench/verify/web/AlienWebWave6Safety.lean" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/web/AlienWebWave6Safety.lean

# Verify the four Init-only AlienWeb + AlienMVC Wave 7 safety models (W7-M1..W7-M4, docs/ALIEN-WEB-WAVE7-DESIGN.md
# §7) with the same proof gate plus whole-prefix SHA-256 pinning (AlienWebWave7Safety.pins), exact regenerated vector
# bytes against tests/web/w7_vectors.sexp, the Wave 7 headline-obligation manifest, synthetic `#print axioms` audit of
# every public theorem (including every `vec_<n>`), and `lean -DwarningAsError=true`. FAILS, exit 1, if lean is missing.
verify-wave7: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/web/AlienWebWave7Safety.lean ] || { echo "ERROR: missing bench/verify/web/AlienWebWave7Safety.lean" >&2; exit 1; }; \
	[ -f bench/verify/web/AlienWebWave7Safety.pins ] || { echo "ERROR: missing bench/verify/web/AlienWebWave7Safety.pins" >&2; exit 1; }; \
	[ -f tests/web/w7_vectors.sexp ] || { echo "ERROR: missing tests/web/w7_vectors.sexp" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/web/AlienWebWave7Safety.lean

# Verify the three Init-only AlienWeb + AlienMVC Wave 7.5 safety models (W75-M1..W75-M3: HEAD framing,
# single byte-range / If-Range / bounded pread slicing, and 103 Early Hints injection freedom & suppression)
# with static scan, required headline-theorem manifest, explicit `#print axioms` audit of every public theorem,
# and `lean -DwarningAsError=true`. FAILS, exit 1, if lean is missing.
verify-wave75: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/web/AlienWebWave75Safety.lean ] || { echo "ERROR: missing bench/verify/web/AlienWebWave75Safety.lean" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/web/AlienWebWave75Safety.lean

# Verify the five Init-only AlienWeb + AlienMVC Wave 8 safety models (W8-M1..W8-M5, docs/ALIEN-WEB-WAVE8-DESIGN.md
# §8) with whole-prefix SHA-256 pinning (AlienWebWave8Safety.pins), exact regenerated vector bytes against
# tests/web/w8_vectors.sexp, the Wave 8 headline/witness manifest, explicit `#print axioms` audit of every
# public theorem (including every `vec_<n>`), and `lean -DwarningAsError=true`. FAILS, exit 1, if lean is missing.
verify-wave8: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/web/AlienWebWave8Safety.lean ] || { echo "ERROR: missing bench/verify/web/AlienWebWave8Safety.lean" >&2; exit 1; }; \
	[ -f bench/verify/web/AlienWebWave8Safety.pins ] || { echo "ERROR: missing bench/verify/web/AlienWebWave8Safety.pins" >&2; exit 1; }; \
	[ -f tests/web/w8_vectors.sexp ] || { echo "ERROR: missing tests/web/w8_vectors.sexp" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --gen-w8-vectors --check; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/web/AlienWebWave8Safety.lean

# Verify AlienWeb core protocol safety proofs (bench/verify/web/AlienWebSafety.lean).
verify-web-core: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/web/AlienWebSafety.lean ] || { echo "ERROR: missing bench/verify/web/AlienWebSafety.lean" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/web/AlienWebSafety.lean

# Verify AlienDB safety proofs (10 contract proofs + model proofs + live alien-lean extracted-code proofs).
verify-db: build/alien-compiler build/alien build/alien-lean build/alien-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f tests/db/verify_txns.aln ] || { echo "ERROR: missing tests/db/verify_txns.aln" >&2; exit 1; }; \
	[ -f bench/verify/db/AlienDbSafety.lean ] || { echo "ERROR: missing bench/verify/db/AlienDbSafety.lean" >&2; exit 1; }; \
	[ -f bench/verify/db/AlienDbSafetyContract.txt ] || { echo "ERROR: missing bench/verify/db/AlienDbSafetyContract.txt" >&2; exit 1; }; \
	[ -f bench/verify/db/AlienDbExtracted.lean ] || { echo "ERROR: missing bench/verify/db/AlienDbExtracted.lean" >&2; exit 1; }; \
	[ -f bench/verify/db/AlienDbExtractedProof.lean ] || { echo "ERROR: missing bench/verify/db/AlienDbExtractedProof.lean" >&2; exit 1; }; \
	[ -f bench/verify/db/AlienDbExtractedContract.txt ] || { echo "ERROR: missing bench/verify/db/AlienDbExtractedContract.txt" >&2; exit 1; }; \
	build/alien --strict-types --caps none --file tests/db/verify_txns.aln --verify-native --json; \
	build/alien --strict-types --caps none --file tests/db/verify_txns.aln --verify --json; \
	./bench/verify/db/check-db-extraction.aln --check; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/db/AlienDbSafety.lean; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/db/AlienDbExtractedProof.lean

# Verify AlienDB Mobile formal safety & convergence proofs (bench/verify/db_mobile/DbMobileProofs.lean, P1-P6).
verify-db-mobile: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/db_mobile/DbMobileProofs.lean ] || { echo "ERROR: missing bench/verify/db_mobile/DbMobileProofs.lean" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/db_mobile/DbMobileProofs.lean

# Mobile media Lean 4 files (generated extraction + proofs; referenced by verify-domains and check-test-hygiene).
MEDIA_LEAN_FILES := bench/verify/media/MediaExtracted.lean bench/verify/media/MediaProofs.lean

# Verify mobile media extracted Lean 4 proofs (bench/verify/media/MediaExtracted.lean + MediaProofs.lean, obligations P1-P3).
verify-media: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	for req in $(MEDIA_LEAN_FILES) bench/verify/media/MediaContract.txt; do \
		[ -f "$$req" ] || { echo "ERROR: missing $$req" >&2; exit 1; }; \
	done; \
	./bench/verify/media/check-media-extraction.aln --check; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/media/MediaProofs.lean

# Verify AlienDW optimizer & storage proofs (bench/verify/dw/DwOptProofs.lean).
verify-dw: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/dw/DwOptProofs.lean ] || { echo "ERROR: missing bench/verify/dw/DwOptProofs.lean" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/dw/DwOptProofs.lean

# Verify AlienPic Wasm Playground safety proofs (bench/verify/playground/PlaygroundGuardProofs.lean).
verify-playground: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/playground/PlaygroundGuardProofs.lean ] || { echo "ERROR: missing bench/verify/playground/PlaygroundGuardProofs.lean" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/playground/PlaygroundGuardProofs.lean

# AlienTouch extracted Lean 4 files (generated extraction + proofs; referenced by verify-touch, verify-domains, and check-test-hygiene).
TOUCH_LEAN_FILES := bench/verify/touch/TouchExtracted.lean bench/verify/touch/TouchExtractedProof.lean

# Verify the Init-only AlienTouch proofs (lib/touch/verify_touch_theorems.lean + extracted bench/verify/touch/TouchExtractedProof.lean)
# with the canonical proof gate, including fresh alien-lean extraction drift and clean-scope contract re-check. FAILS, exit 1, if lean is missing.
verify-touch: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	for req in lib/touch/verify_touch_theorems.lean $(TOUCH_LEAN_FILES) bench/verify/touch/TouchExtractedContract.txt; do \
		[ -f "$$req" ] || { echo "ERROR: missing $$req" >&2; exit 1; }; \
	done; \
	./bench/verify/run_verify.aln --verify-acr-file lib/touch/verify_touch_theorems.lean; \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/touch/TouchExtractedProof.lean

# Verify the AlienBrowser security contracts (verify_sec.aln + verify_sec_v18.aln) and theorems (lib/browser/verify_sec_theorems.lean).
# FAILS, exit 1, if lean is missing.
verify-browser: build/alien-compiler build/alien build/alien-verify build/alien-lean build/alien-run lib/browser/verify_sec.aln lib/browser/verify_sec_v18.aln lib/browser/verify_sec_theorems.lean
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	./build/alien-run --lib-dir lib tests/browser/verify_browser_proofs.aln --require-lean

# AlienGames Lean 4 files (generated extraction + proofs; referenced by verify-game and check-test-hygiene).
GAME_LEAN_FILES := bench/verify/game/GameExtracted.lean bench/verify/game/GameProofs.lean

# Verify AlienGames Lean 4 formal proofs (bench/verify/game/GameExtracted.lean + GameProofs.lean, G-P1..G-P18).
# Fails closed if lean is missing, extraction is stale, or any theorem fails canonical run_verify.aln + GameContract.txt.
verify-game: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	for req in $(GAME_LEAN_FILES) bench/verify/game/GameContract.txt; do \
		[ -f "$$req" ] || { echo "ERROR: missing $$req" >&2; exit 1; }; \
	done; \
	./bench/verify/game/check-game-extraction.aln

# Fail unless bench/verify/contracts_demo.lean equals a fresh `alien-lean` extraction of contracts_demo.aln (shared by
# verify-contracts and verify-domains).
CONTRACTS_FRESH_SH = CD_TMP=$$(mktemp -d); trap 'rm -rf "$$CD_TMP"' EXIT; trap 'exit 1' HUP INT TERM; \
	./build/alien-lean --file bench/verify/contracts_demo.aln --module ContractsDemo --out "$$CD_TMP/contracts_demo.lean" >/dev/null; \
	cmp -s "$$CD_TMP/contracts_demo.lean" bench/verify/contracts_demo.lean || { echo "ERROR: bench/verify/contracts_demo.lean is stale (run build/alien-lean --file bench/verify/contracts_demo.aln --module ContractsDemo --out bench/verify/contracts_demo.lean)" >&2; exit 1; }; \
	echo "[OK] bench/verify/contracts_demo.lean matches a fresh extraction of contracts_demo.aln"

# Verify the auto-extracted contract proofs: contracts_demo.lean must be a fresh extraction of contracts_demo.aln,
# then the canonical proof gate audits every public theorem. FAILS, exit 1, if lean is missing.
verify-contracts: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	$(CONTRACTS_FRESH_SH); \
	./bench/verify/run_verify.aln --verify-acr-file bench/verify/contracts_demo.lean

# Single-file domain proof gates that verify-domains runs in parallel (each also has its own standalone target:
# verify-web-core, verify-wave6, verify-wave7, verify-wave75, verify-wave8, verify-db, verify-db-mobile, verify-media, verify-dw, verify-playground, verify-browser, verify-touch, verify-contracts).
VERIFY_DOMAIN_FILES := bench/verify/web/AlienWebSafety.lean bench/verify/web/AlienWebWave6Safety.lean \
	bench/verify/web/AlienWebWave7Safety.lean bench/verify/web/AlienWebWave75Safety.lean \
	bench/verify/web/AlienWebWave8Safety.lean \
	bench/verify/db/AlienDbSafety.lean bench/verify/db/AlienDbExtractedProof.lean \
	bench/verify/db_mobile/DbMobileProofs.lean bench/verify/media/MediaProofs.lean \
	bench/verify/dw/DwOptProofs.lean bench/verify/playground/PlaygroundGuardProofs.lean \
	lib/browser/verify_sec_theorems.lean lib/touch/verify_touch_theorems.lean \
	bench/verify/touch/TouchExtractedProof.lean bench/verify/contracts_demo.lean

# Run every single-file domain proof gate concurrently (VERIFY_JOBS workers) after one run_verify pre-build and the
# contracts_demo.lean freshness check. FAILS, exit 1, if lean is missing or any gate rejects its file.
verify-domains: build/alien-compiler build/alien build/alien-verify build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	for req in $(VERIFY_DOMAIN_FILES) $(MEDIA_LEAN_FILES) $(TOUCH_LEAN_FILES) lib/browser/verify_sec.aln lib/browser/verify_sec_v18.aln bench/verify/db/AlienDbExtracted.lean bench/verify/db/AlienDbExtractedContract.txt bench/verify/db/AlienDbSafetyContract.txt bench/verify/media/MediaContract.txt bench/verify/touch/TouchExtractedContract.txt bench/verify/web/AlienWebWave7Safety.pins tests/web/w7_vectors.sexp bench/verify/web/AlienWebWave8Safety.pins tests/web/w8_vectors.sexp; do \
		[ -f "$$req" ] || { echo "ERROR: missing $$req" >&2; exit 1; }; \
	done; \
	build/alien-run --lib-dir lib --build-only bench/verify/run_verify.aln >/dev/null; \
	$(CONTRACTS_FRESH_SH); \
	./build/alien-run --lib-dir lib tests/browser/verify_browser_proofs.aln --require-lean --extracted-only; \
	printf '%s\n' $(VERIFY_DOMAIN_FILES) | xargs -d '\n' -P "$(VERIFY_JOBS)" -I{} sh -c 'echo "[verify-domains] $$1"; ./bench/verify/run_verify.aln --verify-acr-file "$$1" || { echo "ERROR: proof gate rejected $$1" >&2; exit 255; }' _ {}

# Verify the AlienOS Layer-0 microkernel Lean 4 formal proofs in bench/verify/os/ (Init-only, 0 sorry,
# 0 custom axioms, 100% #print axioms audited) and the pure-Alien --verify extraction of os_spec_extract.aln.
# FAILS, exit 1, if lean is missing from PATH.
verify-os: build/alien-compiler build/alien build/alien-lean build/alien-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_os_formal_test.aln --require-lean

# Verify the extracted Typed Alien-S refinement proofs and the x86-64 TSO / ARMv8 release-acquire SMP proofs in
# bench/verify/os/extract/ (0-drift re-extraction, static anti-cheating scan, Init-only lean -DwarningAsError=true,
# 100% #print axioms audited). FAILS, exit 1, if lean is missing from PATH.
verify-os-extract: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_os_extract_lean_test.aln --require-lean

# Verify the extracted unified_x64 Typed Alien-S refinement proofs (Cap32 one-shot/ABA, VirtIO-GPU trusted overlay,
# linear moved-page IPC, D4a 8/16-bit VirtIO/IOAPIC ring bounds) in bench/verify/os/extract/ (0-drift re-extraction,
# tail & mid-file mutation rejection, Init-only lean -DwarningAsError=true, 45/45 #print axioms audited).
verify-os-unified-extract: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_os_unified_extract_test.aln --require-lean

# Verify the Typed Alien-S extracted Lean 4 proof suites in bench/verify/alien_s/ (0-drift live
# alien-lean --alien-s --check on AlienSModel/ExtractedA64Hal/ExtractedRuntimeLeaves, isolated LEAN_PATH,
# Init-only import scan, lean --tstack=8192 -DwarningAsError=true, 100% #print axioms audited).
# FAILS, exit 1, if lean is missing from PATH.
verify-alien-s-extract: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	./bench/verify/run_verify.aln --alien-s-extract

# Verify the AlienOS Capstone Lean 4 compositional bridge proofs (C1..C7) in
# bench/verify/os/OsCapstoneBridge.lean (0-drift extraction, canonical scan, static audit,
# Init-only lean -DwarningAsError=true < 30 s, 24/24 #print axioms audited).
verify-os-capstone: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_os_capstone_verify_test.aln --require-lean

# Verify the AlienFS Proven Access Lean 4 proofs (bench/verify/os/{OsAccessExtracted,OsAccessSafety,
# OsAccessObligations,AlienOsAccessCert}.lean: 0-drift re-extraction from lib/os_access.aln, byte-exact
# cert freshness, static gate, lean -DwarningAsError=true, 100% #print axioms, negative mutation tests,
# plus A1..A16 and AOSP1/AOSBS1 runtime parity). FAILS, exit 1, if lean is missing from PATH.
# Run standalone native AlienFS runtime, crash-consistency, fast-log, GC & AlienPic demo suite (no Lean required).
test-alienfs: build/alien-compiler build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_alienfs_test.aln && \
	build/alien-run --lib-dir lib tests/run_alienfs_fuzz_test.aln

test-alienfs-hw-storage: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_alienfs_hw_storage_test.aln

test-alienfs-hw-storage-release: build/alien-compiler build/alien build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_alienfs_hw_storage_test.aln --require-flash --require-kvm --require-footprint

ALIENFS_MODULARITY_BASE_REF ?=
ifdef ALIENFS_MODULARITY_BASE_REF
ALIENFS_MODULARITY_BASE_REF_RAW = $(value ALIENFS_MODULARITY_BASE_REF)
export ALIENFS_MODULARITY_BASE_REF_RAW
ALIENFS_MODULARITY_BASE_ARGS := --base-ref "$$ALIENFS_MODULARITY_BASE_REF_RAW"
else
ALIENFS_MODULARITY_BASE_ARGS :=
endif
test-alienfs-modularity: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_os_fs_modularity_test.aln --require-git-base $(ALIENFS_MODULARITY_BASE_ARGS)

# Run opt-in AlienFS extension suite (os_fs_crypto, os_fs_crypto_aosk, os_fs_query, os_fs_sync, os_fs_compat; no Lean required).
test-alienfs-extensions: build/alien-compiler build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_alienfs_extensions_test.aln

# Run persistent Desktop AlienFS + AOSYNC1 Merkle Space Sync suite (pure + Node >= 24 Wasm32 E2E when supported Node is present; skips Node honestly when absent or < 24).
test-alienfs-desktop-sync: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_alienfs_desktop_sync_test.aln && \
	build/alien --acr --lib-dir lib --file tests/run_alienfs_net_sync_live_test.aln

# Run the no-skip real-browser (Playwright/Chromium) desktop release gate: the interactive desktop journey plus the persistence suite
# (strict IDB CAS/intent/reload, cross-tab Web Lock, Dedicated Worker OPFS) run with --require-browser; fails without node or Chromium.
test-os-desktop-browser: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v node >/dev/null 2>&1 || { echo "[FAIL] test-os-desktop-browser: node not found"; exit 1; }; \
	d=$$(mktemp -d); trap 'rm -rf "$$d"' EXIT; \
	ALIEN_DESKTOP_DIST="$$d" build/alien-run --lib-dir lib examples/alien_os/desktop/build_desktop.aln; \
	ALIEN_DESKTOP_DIST="$$d" ALIEN_REQUIRE_BROWSER=1 node tests/web/desktop_e2e_test.mjs --require-browser; \
	ALIEN_REQUIRE_BROWSER=1 node tests/web/desktop_fs_sync_e2e.mjs --browser-only --require-browser

.PHONY: test-alienfs-footprint
test-alienfs-footprint: build/alien-compiler build/alien build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_alienfs_footprint_test.aln

# Run AlienFS native x86-64 -O2, Wasm32 Node v24 & Typed Alien-S S2 vs C11 -O3 benchmarks, refreshing alienfs_results.json and SVGs.
bench-alienfs: build/alien-compiler build/alien build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib bench/alien_os/alienfs_bench.aln

verify-alienfs: build/alien-compiler build/alien build/alien-lean build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_os_access_test.aln --require-lean; \
	build/alien-run --lib-dir lib bench/verify/run_verify.aln --verify-acr-file bench/verify/os/OsFsFlashJournalSafety.lean; \
	build/alien-run --lib-dir lib tests/run_alienfs_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienfs_extensions_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienfs_wasm_test.aln; \
	build/alien-run --lib-dir lib bench/alien_os/alienfs_bench.aln --check; \
	build/alien-run --lib-dir lib tests/run_os_fs_modularity_test.aln $(ALIENFS_MODULARITY_BASE_ARGS)

# Verify the AlienOS whole-OS composed Proven Access layer (bench/verify/os/{OsWholeSystemExtracted,
# OsWholeSystemSafety,OsWholeSystemObligations,AlienOsWholeSystemCert}.lean: 0-drift re-extraction from
# lib/os_whole_access.aln, byte-exact cert freshness, static gate, exact Lean 4.36.0, -DwarningAsError=true,
# 100% #print axioms, mutation tests, scalar parity, AOSW1 negative manifests, T0/T1/T1-Enc 0 B modularity).
# FAILS, exit 1, if lean is missing.
# AlienKey Vault Lean 4 files (bench/verify/vault/*; zero edits in bench/verify/os/).
VAULT_LEAN_FILES := bench/verify/vault/OsVaultExtracted.lean bench/verify/vault/OsVaultLockDag.lean bench/verify/vault/AlienOsVaultCert.lean bench/verify/vault/OsVaultSafety.lean bench/verify/vault/OsVaultObligations.lean bench/verify/vault/OsVaultSmExtracted.lean bench/verify/vault/OsVaultStateSafety.lean bench/verify/vault/OsVaultV2Extracted.lean bench/verify/vault/OsVaultV2Safety.lean bench/verify/vault/OsVaultV2SmExtracted.lean bench/verify/vault/OsVaultV2StateSafety.lean bench/verify/vault/OsVaultPqExtracted.lean bench/verify/vault/OsVaultPqSafety.lean bench/verify/vault/OsVaultExtExtracted.lean bench/verify/vault/OsVaultExtSafety.lean

# Run AlienKey Vault tests (Lean-free fast path: witnesses, ABI/policy codecs, 44 mutants, 0 B modularity).
test-os-vault: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_os_vault_access_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_store_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_broker_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_integrations_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_v2_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_fuzz_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_modularity_test.aln; \
	build/alien-run --lib-dir lib bench/alien_os/alienvault_bench.aln --check

# Verify AlienKey Vault Lean 4 formal proofs (bench/verify/vault/*, 9 files, 139 public / 159 total, 0 sorry).
verify-alienvault: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	for req in $(VAULT_LEAN_FILES); do \
		[ -f "$$req" ] || { echo "ERROR: missing $$req" >&2; exit 1; }; \
	done; \
	build/alien-run --lib-dir lib tests/run_os_vault_access_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_vault_store_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_broker_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_integrations_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_v2_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_vault_fuzz_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vault_modularity_test.aln; \
	build/alien-run --lib-dir lib bench/alien_os/alienvault_bench.aln --check

verify-os-whole-access: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	[ -f bench/verify/whole_v2/OsWholeSystemSafetyV2.lean ] || { echo "ERROR: missing bench/verify/whole_v2/OsWholeSystemSafetyV2.lean" >&2; exit 1; }; \
	[ -f bench/verify/whole_v3/OsWholeSystemSafetyV3.lean ] || { echo "ERROR: missing bench/verify/whole_v3/OsWholeSystemSafetyV3.lean" >&2; exit 1; }; \
	[ -f bench/verify/whole_v4/OsWholeSystemV4Extracted.lean ] || { echo "ERROR: missing bench/verify/whole_v4/OsWholeSystemV4Extracted.lean" >&2; exit 1; }; \
	[ -f bench/verify/whole_v4/OsWholeSystemSafetyV4.lean ] || { echo "ERROR: missing bench/verify/whole_v4/OsWholeSystemSafetyV4.lean" >&2; exit 1; }; \
	build/alien-run --lib-dir lib bench/verify/run_verify.aln --verify-acr-file bench/verify/whole_v4/OsWholeSystemV4Extracted.lean; \
	build/alien-run --lib-dir lib bench/verify/run_verify.aln --verify-acr-file bench/verify/whole_v4/OsWholeSystemSafetyV4.lean; \
	build/alien-run --lib-dir lib tests/run_os_whole_access_test.aln --require-lean $(ALIENFS_MODULARITY_BASE_ARGS); \
	build/alien-run --lib-dir lib tools/os_whole_audit.aln --canonical --check bench/verify/os/AlienOsWholeSystemCert.lean

# Lean-free subset (--no-lean: Lean is never invoked): kernel discipline, auditor canonical passes, negative manifests,
# scalar parity, modularity.
test-os-whole-access: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_os_whole_access_test.aln --no-lean $(ALIENFS_MODULARITY_BASE_ARGS)

# Verify the AlienOS boot, package and keystore Lean 4 proofs (bench/verify/os/{OsBootAccessExtracted,
# OsBootAccessSafety,OsBootAccessObligations,AlienOsBootCert}.lean: frozen companion inventory and 0-drift
# re-extraction from lib/os_boot_access.aln, byte-exact cert emission from lib/os_boot_cert.aln, static gate,
# lean -DwarningAsError=true, 100% #print axioms, byte-exact Appendix D witnesses, runtime mutation gate, B0
# bounds and B4/B15/B16/B22 sequences, negative tests), then tests/run_os_bpk_codec_test.aln (the boot-pkg codecs,
# BlobRef streaming, SIG-HYBRID-1, the boot KDF, the os_init policy checks and tools/scripts/alien-pkg.aln against
# every Appendix C vector they own), then tests/run_os_vboot_test.aln (lib/os_boot_ctl.aln AOSC codec, selection,
# transitions, BootBackend execution over the shared AlienFS NOR SimMedia fixture, FloorPort sequencing, anchor-copy
# planner, and lib/os_keystore_be.aln + lib/os_keystore_sim.aln), then tests/run_os_keystore_tpm_s1_test.aln
# (lib/os_keystore_tpm_wire.aln and lib/os_keystore_tpm_s1.aln Appendix B.12 conformance vectors, CS-7 ct-eq,
# creation checks, Section 6.2 (i)-(v) verification, 10-step PROVISION and crash cuts over an in-process TCG TPM 2.0
# emulator; external reference TPM simulator hostile-transport validation remains pending), then
# tests/run_os_stage1_commit_test.aln (Appendix B.13 BootHandoff and secret-page wire codecs, Section 6.5 static
# ET_EXEC ELF64 admission across 13 negative classes, lib/os_boot_commit.aln StoreStatusWord/HealthToken/C2..C6/R0/
# phase-2 formatter, and examples/alien_os/boot_stage1/{stage1.aln,stage1_test.aln} Steps 0..10 end to end), then
# tests/run_os_keystore_tpm_test.aln and tests/run_os_keystore_test.aln (lib/os_keystore_tpm.aln runtime TPM 2.0
# MODE-VENDOR sessions/pacing/hostile-transport/os_hal_rot_drv bridge and lib/os_keystore.aln KeystoreCap broker,
# opaque crypto_safe key hierarchy, Root 21/ONESHOT, BootOutcome & Section 8.6 AoskAnchor/genesis), then
# tests/run_os_init_test.aln (lib/os_boot_policy.aln + lib/os_boot_policy_wire.aln companion decoders, lib/os_init.aln
# supervisor core, lib/os_init_pkg.aln verified launch gate/X19-M13/X19-M7/resource broker, and alien-pkg companion/
# strict-runtime CLI), then tests/run_os_bpk_modularity_test.aln (Section 2.1/2.2/2.3 module LOC caps, One-Reader AST
# closure rules across all 9 profiles & 17 negative probes, recursive dotted shadow scan, 10 ELF64 -g .symtab extent
# probes incl. real stage1.aln & T2-native-noTPM, Stage 1 binary tree-shaken trap/module audit, byte-exact Wasm32
# Table/name/Element/trampoline/strip-parity audit, live Node.js run, and env -i isolated bpk-scoped CRYPTO_HITS=0
# check + 10 git fixtures; pass BPK_MODULARITY_BASE_REF=<ref> to override base ref).
# FAILS, exit 1, if lean is missing.
BPK_MODULARITY_BASE_REF ?=
ifdef BPK_MODULARITY_BASE_REF
BPK_MODULARITY_BASE_REF_RAW = $(value BPK_MODULARITY_BASE_REF)
export BPK_MODULARITY_BASE_REF_RAW
BPK_MODULARITY_BASE_ARGS := --base-ref "$$BPK_MODULARITY_BASE_REF_RAW"
else
BPK_MODULARITY_BASE_ARGS :=
endif
verify-alienboot: build/alien-compiler build/alien build/alien-lean build/alien-run build/alien-ir-verify build/alien-pkg
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_os_boot_access_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_boot_sm_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_boot_m5_sm_test.aln --require-lean; \
	build/alien-run --lib-dir lib bench/verify/os/run_boot_protocol_model_check.aln --check; \
	build/alien-run --lib-dir lib tests/run_os_bpk_codec_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_bpk_fuzz_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_bpk_tcb_mir_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_vboot_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_keystore_tpm_s1_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_stage1_commit_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_keystore_tpm_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_keystore_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_init_test.aln; \
	td=$$(mktemp -d); trap 'rm -rf -- "$$td"' EXIT; \
	build/alien --acr -O2 --lib-dir lib --file tests/run_os_keystore_tpm_sim_test.aln --out-elf "$$td/tpm_sim_test"; \
	"$$td/tpm_sim_test"; \
	build/alien --acr -O2 --lib-dir lib --file tests/run_os_bpk_m5_tpm_sim_test.aln --out-elf "$$td/m5_tpm_sim_test"; \
	"$$td/m5_tpm_sim_test"; \
	build/alien --acr -O2 --lib-dir lib --file tests/run_os_bpk_ota_tls_test.aln --out-elf "$$td/ota_tls_test"; \
	"$$td/ota_tls_test"; \
	build/alien-run --lib-dir lib tests/run_os_bpk_real_validation_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_bpk_kvm_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_bpk_spine_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_bpk_m5_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_bpk_modularity_test.aln $(BPK_MODULARITY_BASE_ARGS); \
	build/alien-run --lib-dir lib examples/alien_os/bpk_lab/render_showcase_gif.aln --check

# Run AlienOS Boot, Packages & Keystore native x86-64 -O2, Wasm32 & KVM Stage 1 benchmarks and regenerate bpk_results.json + SVGs.
bench-alienboot: build/alien-compiler build/alien build/alien-run build/alien-ir-verify build/alien-pkg
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib bench/alien_os/run_bpk_bench.aln

# Verify the HW-HAL Proven Device Access Lean 4 proofs (bench/verify/os/{OsDevAccessExtracted,OsDevAccessSafety}.lean:
# 0-drift re-extraction from lib/os_dev_access.aln, H1..H27 inventory, static gate, lean -DwarningAsError=true,
# 100% #print axioms, 11 negative mutation tests, plus runtime parity of all 28 roots and Root 1 parity with
# AlienFS os-acc-chain-alive). FAILS, exit 1, if lean is missing from PATH.
verify-alienhal: build/alien-compiler build/alien build/alien-lean build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_os_dev_access_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_alienhal_platform_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_hal_core_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_rot_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_bus_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_brokers_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_flash_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_auth_rng_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_drivers_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_integration_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_hal_capstone_a64_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_hal_freestanding_t0_test.aln

# Verify the AlienOS desktop decision kernel (Track osh-1), R1+R2 wrapper state machines, Section 3.3/4.2/7.7
# protocol state machines, and Section 5/8 compositor & media state machines: runtime witnesses, AOSD1 golden vector,
# and Lean 4 gates over OsUiAccess* + AlienOsDesktopCert + OsUiHwSm* + OsUiProtoSm* + OsUiMediaSm* + OsUiCompositor*.
verify-os-ui: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_os_ui_access_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_ui_hw_sm_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_ui_proto_sm_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_ui_media_comp_sm_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_ui_v2_sm_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_ui_end2end_test.aln --require-lean; \
	TD=$$(mktemp -d); trap 'rm -rf "$$TD"' EXIT; trap 'exit 1' HUP INT TERM; \
	build/alien-run --lib-dir lib examples/alien_os/desktop/desktop_audio_dsp.aln --out-dir "$$TD"; \
	build/alien-run --lib-dir lib bench/verify/run_verify.aln --verify-acr-file "$$TD/alien_audio_dsp.cert.lean"

# Run the AlienOS desktop suite (runtime checks; Lean and KVM gates run when lean / /dev/kvm are available).
test-os-desktop: build/alien-compiler build/alien build/alien-lean build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_os_ui_access_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_ui_hw_sm_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_ui_proto_sm_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_ui_media_comp_sm_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_ui_v2_sm_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_desktop_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_desktop_svc_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_desktop_hw_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_desktop_hw_kvm_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_desktop_hw_a64_test.aln; \
	build/alien-run --lib-dir lib examples/alien_os/desktop/apps/test_desktop_apps.aln; \
	build/alien-run --lib-dir lib examples/alien_os/desktop/render_showcase_gif.aln --check; \
	d=$$(mktemp -d); trap 'rm -rf "$$d"' EXIT; \
	ALIEN_DESKTOP_DIST="$$d" build/alien-run --lib-dir lib examples/alien_os/desktop/build_desktop.aln; \
	if command -v node >/dev/null 2>&1; then ALIEN_DESKTOP_DIST="$$d" node tests/web/desktop_e2e_test.mjs && ALIEN_DESKTOP_DIST="$$d" node tests/web/desktop_vault_e2e_test.mjs && node tests/web/desktop_media_v2_e2e.mjs; else echo "[SKIP] tests/web/desktop_e2e_test.mjs: node not found"; echo "[SKIP] tests/web/desktop_media_v2_e2e.mjs: node not found"; fi
	build/alien-run --lib-dir lib tests/run_os_pkg_verify_wasm_test.aln
	build/alien-run --lib-dir lib tests/run_alienfs_desktop_sync_test.aln

# Run the AlienOS /os/ Wasm32 interactive demo suite (pure properties, compiled wasm32-web E2E, Capstone V2/V2.1
# vTPM/KeystoreCap/AOSKBLK1 CoW & NEG-11/NEG-12 checks, CSP hash pins, byte-size ratchets, and optional Chromium E2E).
test-os-wasm: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib examples/alien_os/test_os_fuzz.aln; \
	build/alien-run --lib-dir lib examples/alien_os/test_os_wasm.aln; \
	d=$$(mktemp -d); trap 'rm -rf "$$d"' EXIT; \
	build/alien-run --lib-dir lib examples/alien_os/build_os_wasm.aln --out-dir "$$d"; \
	if command -v node >/dev/null 2>&1; then ALIEN_OS_DIST="$$d" node tests/web/os_wasm_e2e_test.mjs; else echo "[SKIP] tests/web/os_wasm_e2e_test.mjs: node not found"; fi

# Verify the AlienNet decision-kernel Lean 4 proofs (bench/verify/os/{OsNetAccessExtracted,OsNetAccessSafety,
# OsNetAccessObligations,AlienOsNetCert,OsNetAccessBridge}.lean, bench/verify/os/OsNetWlV4CompExtracted.lean,
# bench/verify/os/OsNetWlV4CompSafety.lean: 0-drift re-extraction from lib/os_net_access.aln and lib/os_whole_wl_v4_access.aln,
# byte-exact certificate freshness, N17 AlienFS provenance bridge, lean -DwarningAsError=true, 100% #print axioms,
# mutation tests, constant-time lib/crypto_wl.aln --ct-check-all, plus the runtime kernel, URL, AOSN1, ABI, L2/L3/UDP,
# DNS, NetBroker core, pipeline, FLOW, HTTP/1.1, host TLS/TCP, T2 host-loop, and modularity checks). FAILS, exit 1, if lean is missing.
verify-aliennet: build/alien-compiler build/alien build/alien-lean build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-ir-verify --lib-dir lib --file lib/crypto_wl.aln --ct-check-all; \
	build/alien-ir-verify --lib-dir lib --arch aarch64 --file lib/crypto_wl.aln --ct-check-all; \
	build/alien-run --lib-dir lib tests/run_os_net_access_test.aln --require-lean; \
	build/alien-run --lib-dir lib bench/verify/run_verify.aln --audit-lean-file bench/verify/os/OsNetHardeningSafety.lean; \
	lean -DwarningAsError=true bench/verify/os/OsNetHardeningSafety.lean; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_access_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_v4_access_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_v4_composition_test.aln --require-lean; \
	build/alien-run --lib-dir lib tests/run_os_net_ble_v4_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wpa3_v4_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_failover_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_l2l3_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_dns_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_pipe_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_flow_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_proto_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_v3_policy_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_tcp_srv_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_dualstack_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_modularity_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_integration_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_mock_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_flow_exec_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_fuzz_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_tcp_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_hal_link_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_browser_tab_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_tls_native_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_tls_live_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_quic_v1_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_h2_doh_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wasm_tab_v2_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_e2e_interop_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_fuzz_security_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_freestanding_test.aln --require-lean

# Run the AlienNet runtime checks only (no Lean): kernel roots, URL grammar, AOSN1, ABI, L2/L3/UDP, DNS, NetBroker core, pipeline, FLOW, HTTP/1.1, host TLS/TCP, T2 host-loop, modularity, native integration, hosted FLOW execution, deterministic mutation fuzzing, native TCP, HW-HAL link/Roughtime, native TLS 1.3 / T1-TLS, and freestanding leaves.
test-aliennet: build/alien-compiler build/alien build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_os_net_access_test.aln; \
	build/alien-run --lib-dir lib tests/run_crypto_wl_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_access_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_v4_access_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wpa3_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wpa3_v4_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_ble_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_ble_v4_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wpan_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wwan_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_failover_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_e2e_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_v4_composition_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_parity_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_fuzz_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wl_lab_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_l2l3_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_dns_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_pipe_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_flow_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_proto_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_v3_policy_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_tcp_srv_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_dualstack_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_modularity_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_integration_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_mock_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_flow_exec_test.aln; \
	build/alien-run --lib-dir lib tests/run_aliennet_fuzz_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_tcp_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_hal_link_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_browser_tab_test.aln; \
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	build/alien --acr --lib-dir lib --file tests/run_os_net_v2_transports_test.aln --bin "$$tmp/os_net_v2_transports_test"; \
	"$$tmp/os_net_v2_transports_test"; \
	build/alien-run --lib-dir lib tests/run_os_net_tls_native_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_tls_live_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_quic_v1_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_h2_doh_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_wasm_tab_v2_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_e2e_interop_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_fuzz_security_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_net_freestanding_test.aln; \
	build/alien-run --lib-dir lib bench/alien_os/aliennet_bench.aln --check; \
	build/alien-run --lib-dir lib bench/os_net/run_bench.aln --check

# Run the AlienOS Networking v3 apples-to-apples comparative benchmark suite (Suites 1..4, results.json & 4 SVGs).
bench-aliennet: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib bench/os_net/run_bench.aln; \
	build/alien-run --lib-dir lib bench/os_net/run_bench.aln --check

# Run the HW-HAL core API suites (docs/ALIEN-OS-HW-HAL-DESIGN.md Sections 3 and 11): the strict pure build of
# lib/os_hal_types.aln, the pure builds of lib/os_hal_leaf.aln and lib/os_hal_core.aln, the os_hal_types/
# os_hal_core unit and adversarial suite, the layer-1 Typed Alien-S leaf verification and execution suite, the
# modularity suite (profile manifests, import closures, forbidden-import probes, build_hal.aln linked deltas,
# zero-crypto-edit), and the firmware-table parser suite.
test-os-hal: build/alien-compiler build/alien build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	build/alien --caps none --strict-types --lib-dir lib --file lib/os_hal_types.aln --bin "$$tmp/os_hal_types.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_leaf.aln --bin "$$tmp/os_hal_leaf.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_core.aln --bin "$$tmp/os_hal_core.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_uart.aln --bin "$$tmp/os_hal_uart.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_gpio.aln --bin "$$tmp/os_hal_gpio.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_spi.aln --bin "$$tmp/os_hal_spi.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_i2c.aln --bin "$$tmp/os_hal_i2c.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_dma.aln --bin "$$tmp/os_hal_dma.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_spinor.aln --bin "$$tmp/os_hal_spinor.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_spinand.aln --bin "$$tmp/os_hal_spinand.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_sim_bus.aln --bin "$$tmp/os_hal_sim_bus.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_fdt.aln --bin "$$tmp/os_hal_fdt.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_acpi.aln --bin "$$tmp/os_hal_acpi.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_pci.aln --bin "$$tmp/os_hal_pci.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_iommu.aln --bin "$$tmp/os_hal_iommu.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_sim_plat.aln --bin "$$tmp/os_hal_sim_plat.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_gic.aln --bin "$$tmp/os_hal_gic.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_psci.aln --bin "$$tmp/os_hal_psci.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_tpm.aln --bin "$$tmp/os_hal_tpm.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_otp.aln --bin "$$tmp/os_hal_otp.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_stage1.aln --bin "$$tmp/os_hal_stage1.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_rot_drv.aln --bin "$$tmp/os_hal_rot_drv.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_time.aln --bin "$$tmp/os_time.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_time_auth.aln --bin "$$tmp/os_time_auth.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_rng.aln --bin "$$tmp/os_rng.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_power.aln --bin "$$tmp/os_power.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_power_xn.aln --bin "$$tmp/os_power_xn.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_flash_ro.aln --bin "$$tmp/os_hal_flash_ro.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_flash.aln --bin "$$tmp/os_hal_flash.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_sim_flash.aln --bin "$$tmp/os_hal_sim_flash.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_nvme.aln --bin "$$tmp/os_hal_nvme.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_sim_dev.aln --bin "$$tmp/os_hal_sim_dev.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_xhci.aln --bin "$$tmp/os_hal_xhci.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_hid.aln --bin "$$tmp/os_hal_hid.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_inputd.aln --bin "$$tmp/os_hal_inputd.bin"; \
	build/alien --caps none --lib-dir lib --file lib/os_hal_sensor.aln --bin "$$tmp/os_hal_sensor.bin"; \
	build/alien-run --lib-dir lib tests/run_os_hal_core_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_hal_leaf_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_hal_modularity_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_platform_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_rot_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_bus_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_brokers_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_flash_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_auth_rng_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_drivers_test.aln; \
	build/alien-run --lib-dir lib tests/run_alienhal_integration_test.aln; \
	build/alien-run --lib-dir lib tests/run_os_hal_capstone_a64_test.aln $(OS_HAL_A64_ARGS); \
	build/alien-run --lib-dir lib tests/run_os_hal_freestanding_t0_test.aln; \
	build/alien-run --lib-dir lib bench/alien_os/alienhal_bench.aln --check

# Run the full AlienOS HW-HAL Section 10 benchmark suite (native x86-64 -O2, Typed Alien-S S2 seqlock
# leaf, Wasm32 -O2, C11 -O3 twin, linked-delta footprints, JSON + responsive Light/Dark SVGs).
bench-alienhal: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run -O2 --lib-dir lib bench/alien_os/alienhal_bench.aln

# Run the AlienOS unified SMP + Ring-3 KVM suite (D4a MMIO/ISA MIR gate, pre-KVM ELF64/CLI/file guards,
# Ring-3 AC/DF/UMIP witness, --nosmap/--noumip, watchdog, XSAVE, VirtIO-Blk/Net/GPU/Input, Cap32, IPC, faults).
test-os-unified: build/alien-compiler build/alien-ir-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	build/alien-run --lib-dir lib tests/run_os_unified_test.aln

# Run the AlienOS Capstone Wave-1 full adversarial & positive KVM suite (preflight, offline packer/leaf gates,
# 4-vCPU KVM verified boot + FloorPort + AlienFS persistence + cold reboot, NEG-1/2/3/7D/8, strict VMM CLI).
test-os-capstone: build/alien build/alien-compiler build/alien-ir-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	./build/alien-run --lib-dir lib tests/run_os_capstone_test.aln --require-kvm

# Run the AlienOS Unified AArch64 suite (Tier-1 --strict-unpriv MIR + provenance + bit-for-bit x86-64/AArch64
# execution under qemu-aarch64, Tier-2 freestanding clang EM_AARCH64 compile gate, and A64-T8 honest gating).
test-os-unified-a64: build/alien-compiler build/alien-ir-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	./build/alien-run --lib-dir lib tests/run_os_unified_a64_test.aln --require-a64-user
# AlienOS Capstone V2.1 (W1/W2/W3) live KVM vTPM 2.0 CRB, KeystoreCap, AOSKBLK1 CoW & C-PQ1 test suite.
test-os-capstone-v21: build/alien build/alien-compiler build/alien-ir-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	./build/alien-run --lib-dir lib tests/run_os_capstone_v21_test.aln --require-kvm

# AlienOS Capstone V2.1 real in-guest Post-Quantum Stage-1 (CAPSTONE_PQ_STAGE1=1) & live KVM NEG-13 matrix.
test-os-capstone-pq: build/alien build/alien-compiler build/alien-ir-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	W=$$(mktemp -d "$${TMPDIR:-/dev/shm}/alien_os_capstone_pq.XXXXXX" 2>/dev/null || mktemp -d); \
	trap 'rm -rf "$$W"' EXIT; \
	./build/alien-run --lib-dir lib tests/run_os_capstone_v21_test.aln --pq --require-kvm "$$W"

# AlienOS Capstone live KVM (V1 + V2.1) -> AOSW1/AOSWS1 Whole-OS Proven Access bridge suite.
test-os-capstone-aosw1: build/alien build/alien-compiler build/alien-ir-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	./build/alien-run --lib-dir lib tests/run_os_capstone_aosw1_test.aln --require-kvm

# AlienOS Capstone live KVM V2.1 TPM-anchor -> AOSW3 Whole-OS Proven Access V3 audit + 12-case hostile mutation matrix.
test-os-capstone-aosw3: build/alien build/alien-compiler build/alien-ir-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	./build/alien-run --lib-dir lib tests/run_os_capstone_aosw3_test.aln --require-kvm

# AlienOS Capstone live KVM V2.1 TPM-anchor -> AOSW4 Whole-OS Proven Access V4 host-bound audit + Lean cert + 17-case hostile matrix.
test-os-capstone-aosw4: build/alien build/alien-compiler build/alien-ir-verify build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	./build/alien-run --lib-dir lib tests/run_os_capstone_aosw4_test.aln --require-kvm

test-os-capstone-dyn-pkg: build/alien build/alien-compiler build/alien-ir-verify build/alien-run build/alien-pkg
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	./build/alien-run --lib-dir lib tests/run_os_capstone_dyn_pkg_test.aln --require-kvm

# Verify the generic hardware sensor-interlock FSM Lean 4 proof (bench/verify/interlock/InterlockFsm.lean),
# zero-drift alien-lean extracted proofs for all 4 embedded reference modules (bench/verify/interlock/EmbeddedKitProofs.lean),
# and compiled-binary equivalence + SHA-256 tamper detection (bench/verify/interlock/interlock_fsm.aln).
verify-interlock: build/alien-compiler build/alien build/alien-run build/alien-lean \
	bench/verify/interlock/InterlockFsm.lean bench/verify/interlock/EmbeddedKitProofs.lean \
	bench/verify/interlock/DspSignalExtracted.lean bench/verify/interlock/InterlockExtracted.lean \
	bench/verify/interlock/Crc8FrameExtracted.lean bench/verify/interlock/PowerBudgetExtracted.lean
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	build/alien-run --lib-dir lib tests/run_interlock_verify_test.aln --require-lean

# Regenerate the checked-in extracted bridge modules (bench/verify/crypto/*Extracted.lean and shared extracted
# modules such as bench/verify/db/AlienDbExtracted.lean) from shipped sources with alien --expand-macros +
# alien-lean --roots (the module/source/roots table lives in run_verify.aln).
crypto-extract: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); export PATH="$(TOOL_PATH)"; \
		./bench/verify/run_verify.aln --crypto-extract; \
		./bench/verify/crypto/check-chacha-ghash-extraction.aln --check

# Verify the crypto Lean 4 proofs bench/verify/crypto/*.lean through `run_verify.aln --verify-acr-file`: the static
# gate, an exact full-module import allowlist, a fresh re-extraction of every extracted bridge module (any stale or
# hand-edited byte fails), dependencies built into an isolated LEAN_PATH, then `lean -DwarningAsError=true` with
# every public theorem axiom-audited. FAILS, exit 1, if lean is missing.
verify-crypto-lean: build/alien-compiler build/alien build/alien-lean build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/crypto/run_verify_crypto.aln --lean-only

# Canonical full cryptography CI gate (pure Alien driver tests/crypto/run_verify_crypto.aln):
#   1. All bench/verify/crypto/*.lean files via `run_verify.aln --verify-acr-file` (0 sorry, 100% `#print axioms`)
#      + hand-edited Field25519, ML-DSA, P-256, ChaCha20/GHASH and TLS/QUIC provenance negatives and live
#      extraction drift checks (check-{mldsa,p256,crypto,aes-poly,chacha-ghash,tls-quic}-extraction.aln --check)
#      (FAILS without lean).
#   2. `tests/run_pkg_test.aln crypto` (14 zero-cap compiles + crypto, scalar25519, ML-KEM, ML-DSA,
#      HPKE/X-Wing, JWKS, P-256 fast path, crypto_safe, Wycheproof/ACVP, Wycheproof corpus, ACVP PQC KATs, SHA-256 and
#      SHA-512 HW parity, linked dudect smoke across -O1/-O2/GC64K/AArch64).
#   3. Remaining tests/crypto/*_test.aln (bitsliced AES CT, OS CSPRNG/SecretBuf, HW AEAD v2 via its driver with
#      ALIEN_NO_HW_AEAD=1 and qemu-aarch64, ML-DSA X.509 with live OpenSSL,
#      crypto_safe compile-time misuse rejection + GCM-SIV CT-taint audit).
#   4. dudect positive control (`ct_dudect_harness.aln`).
#   5. All 6 OpenSSL 3.5+ differential drivers (`tests/crypto/diff_*.py`, PYTHON3 default /usr/bin/python3).
#   6. Two-level CT-taint verifier (`alien-ir-verify --ct-check` via `tests/crypto/ct_taint_test.aln`) and the
#      machine-code audit of every hand-emitted crypto leaf (`alien-ir-verify --ct-leaf` via
#      `tests/crypto/ct_leaf_audit_test.aln`).
#   7. PQ ACR TLS / QUIC suites (t63_acr_tls_aes256_mldsa_pq, t64_acr_quic_pq_hw_aead; x86-64 + qemu-aarch64).
#   8. Repository crypto footgun audit, strict pure imports, and Web Live import-size budget.
# Set VERIFY_CRYPTO_STRICT=1 to fail on any [SKIP].
verify-crypto: build/alien-compiler build/alien build/alien-lean build/alien-run build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/crypto/run_verify_crypto.aln

# Run the opt-in ACR AArch64 compilation & QEMU verification suite
# QEMU_AARCH64=<path> overrides the qemu-aarch64 lookup (default: /usr/bin, /bin, /usr/local/bin, then PATH).
QEMU_AARCH64 ?=
test-acr-a64: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tests/acr/run-acr-a64-tests.aln $(if $(QEMU_AARCH64),--qemu "$(QEMU_AARCH64)")

# Run the opt-in ACR vs stock air-m4b head-to-head actor benchmark harness
bench-acr: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib bench/acr/run_acr_bench.aln

air-m2-selftest: build/alien-compiler build/alien-compiler-selftest build/alien build/alien-air-eval build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_air_m2_selftest.aln

air-m3-selftest: build/alien-compiler build/alien-compiler-selftest build/alien build/alien-air-eval build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_air_m3_selftest.aln

air-m4b-selftest: build/alien-compiler build/alien-compiler-selftest build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_air_m4b_selftest.aln

# x86-64 W^X JIT gate: live JIT/sandboxes/defmacro, CLI --jit-aln (x86-64 + aarch64 via qemu-aarch64), PT_NOTE
# capability checks, and the compiler self-hosting defmacro to a fixed point
air-m4b-jit-selftest: build/alien-compiler build/alien-compiler-selftest build/alien build/alien-run build/xa_cli_all.aln
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_air_m4b_jit_selftest.aln

air-m5a-selftest: build/alien-compiler build/alien-compiler-selftest build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_air_m5a_selftest.aln

air-m5b-selftest: build/alien-compiler build/alien build/alien-link build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/run_air_m5b_selftest.aln

# Feature checks: contracts/trace/profile/driver flags/XAO7/stage0 entry
air-m6-selftest: build/alien-compiler build/alien build/alien-link build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/air_m6_features_test.aln

# Self-host: exact Stage-2 == Stage-3 plus Stage-2 manifest/daemon/profile/trace/contracts
air-m6-selfhost: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tests/air_m6_selfhost.aln

# Run the consolidated full verification gate (test + examples + test-db-mobile + verify + stage0-smoke, zero duplicate
# runs): the W7 vector check, `alien-runner all` (test + examples + one core run_verify.aln reusing the test-wave
# lean/ir-verify logs, in gate mode so tracked verif_results.json, SVGs and Markdown stay untouched), the AlienDB
# Mobile suites, then the domain Lean proof gates.
check: all $(SELFTEST_COMPILER_DEP) stage0-smoke
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/gen-w7-vectors.aln --check
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/gen-w8-vectors.aln --check
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" UPDATE_BENCH_DOCS=0 CC="$(CC)" MAKE="$(MAKE)" build/alien-runner all
	@$(MAKE) --no-print-directory test-db-mobile test-alienfs-desktop-sync
	@UPDATE_BENCH_DOCS=0 $(MAKE) --no-print-directory verify-acr verify-ml verify-crypto verify-mvc verify-domains verify-os verify-os-extract verify-os-unified-extract verify-os-capstone verify-alienboot verify-os-ui verify-audio-rt verify-game verify-ml-mobile verify-alienfs verify-os-whole-access verify-alienvault

# Run pure-Alien differential fuzzer with Lean 4 oracle
fuzz: all
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-runner fuzz

# Native ML utilities are opt-in and do not change the core tools build.
ALN_TOOLS_COMPILER ?= build/alien
ALN_TOOLS_BACKEND ?=
ALN_TOOL_NAMES := aln_ckpt_tool aln_scorecard_report aln_recsys_runner
ALN_TOOL_BINS := $(addprefix build/aln/,$(ALN_TOOL_NAMES))
ALN_TOOL_LIBS := $(wildcard lib/*.aln) lib/ml/math_pure.aln
# The model server is an ACR HTTP front plus an engine process that links the in-process ML runtime.
ALN_SERVE_BINS := build/aln/aln_serve_daemon build/aln/aln_serve_engine
ALN_SERVE_LIBS := $(wildcard lib/*.aln lib/ml/*.aln)
ALN_TOOLS_RECSYS ?= $(ML_RT_BUILD)/alien-recsys-e2e

.PHONY: build-aln-tools test-aln-tools
build-aln-tools: $(ALN_TOOL_BINS) $(ALN_SERVE_BINS)

build/aln/%: tools/aln/%.aln $(ALN_TOOLS_COMPILER) $(ALN_TOOLS_BACKEND) $(ALN_TOOL_LIBS) | build
	@mkdir -p build/aln
	"$(ALN_TOOLS_COMPILER)" $(if $(ALN_TOOLS_BACKEND),--compiler "$(abspath $(ALN_TOOLS_BACKEND))") -O2 --lib-dir lib --file "$<" --bin "$@"

build/aln/aln_serve_daemon: tools/aln/aln_serve_daemon.aln $(ALN_TOOLS_COMPILER) $(ALN_TOOLS_BACKEND) $(ALN_SERVE_LIBS) | build
	@mkdir -p build/aln
	"$(ALN_TOOLS_COMPILER)" $(if $(ALN_TOOLS_BACKEND),--compiler "$(abspath $(ALN_TOOLS_BACKEND))") --acr -O2 --lib-dir lib --file "$<" --bin "$@"

# --link-exe links through the host C compiler driver; run the engine with LD_LIBRARY_PATH=$(ML_RT_BUILD).
build/aln/aln_serve_engine: tools/aln/aln_serve_engine.aln $(ALN_TOOLS_COMPILER) $(ALN_TOOLS_BACKEND) $(ALN_SERVE_LIBS) $(ML_RT_BUILD)/libalien_ml_rt.so | build
	@command -v cc >/dev/null 2>&1 || { printf '[SKIP] build-aln-tools: cc not found (aln_serve_engine)\n'; exit 1; }
	@mkdir -p build/aln
	"$(ALN_TOOLS_COMPILER)" $(if $(ALN_TOOLS_BACKEND),--compiler "$(abspath $(ALN_TOOLS_BACKEND))") -O2 --lib-dir lib --file "$<" \
		--link-exe "$@" --link-lib alien_ml_rt --link-dir "$(abspath $(ML_RT_BUILD))"

$(ML_RT_BUILD)/alien-recsys-e2e: $(ML_RT_DIR)/alien_recsys_e2e.c $(ML_RT_HEADERS)
	@command -v "$(firstword $(CC))" >/dev/null 2>&1 || { printf '[SKIP] test-aln-tools: %s not found\n' '$(firstword $(CC))'; exit 1; }
	@mkdir -p $(ML_RT_BUILD)
	$(CC) -O3 -std=c11 -Wall -Wextra -Werror -pthread "$<" -lm -ldl -o "$@"

test-aln-tools: build-aln-tools $(ALN_TOOLS_RECSYS)
	sh tools/aln/test_aln_tools.sh build/aln "$(ALN_TOOLS_RECSYS)" "$(abspath $(ML_RT_BUILD))" "$(ALN_TOOLS_COMPILER)"

# Fast (<1s) check that compiler/web/multi_target tests and Lean proofs are wired with zero orphans or verify: duplicates.
check-test-hygiene: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/check-test-hygiene.aln

# Perf & compile-time guard v3.0 (tools/scripts/check_perf_guard.aln + tools/scripts/perf_guard/*.aln, budgets in
# bench/perf_guard/budgets.json): 32-core dynamic work queue, 4-counter PMU (instructions, cycles, branches,
# branch-misses), Cachegrind copy-volume guard, real Linux /proc/self RSS scenarios, multi-target format validation
# (ELF 4-bucket, Mach-O64, COFF/PE64, Wasm32, AMBC), 5 isolated single-codec tree-shaking guards, multi-pillar apps,
# developer-loop latency, and fail-closed budget-diff enforcement.
# RATCHET=1 tightens beaten budgets (never loosens); PERF_GUARD_ARGS passes extra flags (--cpus, --only, --json-out,
# --baseline, --no-perf, --allow-unbudgeted); PERF_GUARD_BASE sets base ref for check-perf-guard-diff.
PERF_GUARD_ARGS ?=
PERF_GUARD_BASE ?= origin/main
PERF_GUARD_RATCHET = $(if $(filter 1,$(RATCHET)),--ratchet)
PERF_GUARD_STRICT = $(if $(filter 1,$(RATCHET)),,--strict-profile)
check-perf-guard: build/alien-compiler build/alien build/alien-run build/alien-eval build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); st=$$(PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/check_perf_guard.aln --self-test 2>&1) || { printf '%s\n' "$$st"; exit 2; }; \
	PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/check_perf_guard.aln --full --heavy $(PERF_GUARD_STRICT) $(PERF_GUARD_RATCHET) $(PERF_GUARD_ARGS)

check-perf-guard-quick: build/alien-compiler build/alien build/alien-run build/alien-eval build/alien-ir-verify
	@set -eu; $(SCRIPT_CACHE_SH); st=$$(PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/check_perf_guard.aln --self-test 2>&1) || { printf '%s\n' "$$st"; exit 2; }; \
	PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/check_perf_guard.aln --quick $(PERF_GUARD_STRICT) $(PERF_GUARD_RATCHET) $(PERF_GUARD_ARGS)

check-perf-guard-diff: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/check_perf_guard.aln --check-budget-diff "$(PERF_GUARD_BASE)" $(PERF_GUARD_ARGS)

bisect-perf-guard: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-run --lib-dir lib tools/scripts/bisect_perf_guard.aln $(PERF_GUARD_ARGS)

# Regenerate all 16 managed benchmark outputs (12 SVG charts under docs/assets/bench-*.svg plus README.md, docs/benchmarks.md, docs/concurrency-guide.md, and docs/ML-GUIDE.md; pure Alien, zero python3)
update-bench-docs: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tools/scripts/update-bench-docs.aln

# Synchronize shifted #L<line> source deep links and verify doc links/anchors (pure Alien, zero python3)
sync-doc-links: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./tools/scripts/sync-doc-links.aln

# Verify the Alien-ML Lean 4 proofs bench/verify/ml/*.lean (arena/plan memory safety, lossless speculative decoding,
# Q8_0/Q4 quantization bounds, TP4 serving safety) through the m13 driver: one parallel batch (VERIFY_JOBS workers) compiles and audits
# each file exactly once with `run_verify.aln --verify-acr-file` (the verify-acr gate: static scan, then
# `lean -DwarningAsError=true` with a synthetic `#print axioms` per public theorem, standard axioms only, and the gate's
# audited count must equal the driver's own theorem count), alongside the gate's `--scan-lean-file` on each file and
# the Neon R32 bypass regression (each fixture must fail that gate while plain lean compiles it silently).
# FAILS, exit 1, if lean is missing, like verify-acr: the proofs are the point of this target.
verify-ml: build/alien-compiler build/alien build/alien-run
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)"; \
	command -v lean >/dev/null 2>&1 || { echo "ERROR: lean not found in PATH" >&2; exit 1; }; \
	for req in ArenaPlanProofs QuantBoundProofs SpecDecodeProofs ServingSafetyProofs RecSysProofs; do \
		[ -f "bench/verify/ml/$$req.lean" ] || { echo "ERROR: missing bench/verify/ml/$$req.lean" >&2; exit 1; }; \
	done; \
	build/alien-run --lib-dir lib --build-only bench/verify/run_verify.aln >/dev/null; \
	build/alien-run --lib-dir lib tests/ml/m13_lean_ml_proofs_test.aln --require-lean --jobs "$(VERIFY_JOBS)"

# Run Lean 4 formal verifiability benchmark (FAILS, exit 1, if lean is missing: the proof stages are the point of this target; pure Alien harness, zero python3)
# Note: verify-crypto already runs all 24 crypto Lean files + drift checks, so verify-crypto-lean is not repeated here,
# and verify-domains already runs every single-file domain gate (web-core, wave6, wave7, wave75, db, dw, browser, touch,
# contracts) in parallel. With UPDATE_BENCH_DOCS=0 (gate mode) run_verify extracts once and writes its JSON to a temp
# file, leaving the tracked bench/verify/verif_results.json and docs untouched; otherwise (benchmark mode) it reports
# the median of 5 extractions, rewrites verif_results.json and regenerates the benchmark docs itself.
verify: all verify-acr verify-ml verify-crypto verify-mvc verify-domains verify-os verify-os-extract verify-os-unified-extract verify-alien-s-extract verify-os-capstone verify-alienfs verify-aliennet verify-alienboot verify-alienhal verify-os-ui verify-interlock verify-audio-rt verify-game verify-ml-mobile verify-os-whole-access verify-alienvault
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-runner deps
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" UPDATE_BENCH_DOCS="$${UPDATE_BENCH_DOCS:-1}" ./bench/verify/run_verify.aln

# Run 7-language head-to-head benchmark (Alien vs Python vs Node.js vs C vs Rust vs Go vs Erlang)
# bench/run_bench.aln gates update-bench-docs on full 7-language runs and honors UPDATE_BENCH_DOCS=0.
bench: all
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-runner deps
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" ./bench/run_bench.aln

# Build and run all pure-Lisp showcase examples
examples: all
	@set -eu; $(SCRIPT_CACHE_SH); PATH="$(TOOL_PATH)" build/alien-runner examples

# Cold first-time Stage-0 bootstrap on a fresh Linux x86-64 host. EXCEPTION to the kernel-only rule for the compiler: it needs a C11
# compiler ($(CC)) + libm once to build tools/bootstrap/stage0_vm.c; after Stage-1 no gcc/as/ld/libc/Python is ever used.
ifdef DARWIN_HOST
# Cold bootstrap on macOS Apple Silicon: build/alien-bootstrap is a native arm64 Mach-O Stage-1 compiler, linked by
# clang from BOOTSTRAP_OBJ (a Mach-O object cross-built elsewhere, e.g. on Linux with
# `build/alien-compiler --call xa-compile-air-obj-cli -- --target aarch64-apple-darwin -O2 --aln-manifest <m> --out-obj
# stage1_macos.o`, where <m> lists src/xa_compiler_all.aln and tools/cli/xa_compiler_main.aln) or, without it, compiled
# by the C Stage-0 VM (tools/bootstrap/stage0_vm.c built with Apple clang); `make compiler` then self-hosts it to the
# Mach-O fixed point.
BOOTSTRAP_OBJ ?=
bootstrap: build src/xa_compiler_all.aln $(COMPILER_MAIN)
	@set -eu; s0d=$$(mktemp -d build/.stage0.XXXXXX); \
	trap 'rm -rf -- "$$s0d"' EXIT; trap 'exit 1' HUP INT TERM; \
	if [ -n "$(BOOTSTRAP_OBJ)" ]; then \
		echo "[bootstrap] linking $(BOOTSTRAP_OBJ) into build/alien-bootstrap"; \
		cp -- "$(BOOTSTRAP_OBJ)" "$$s0d/stage1.o"; \
	else \
		$(CC) -O2 -std=c11 -Wall -Wextra -o "$$s0d/stage0_vm" tools/bootstrap/stage0_vm.c -lm; \
		echo "[Stage-0] compiling src/xa_compiler_all.aln + $(COMPILER_MAIN) to an arm64 Mach-O object in the C VM (slow; progress every $${ALIEN_HEARTBEAT_SECS:-30}s)..."; \
		sh tools/bootstrap/heartbeat.sh Stage-0 "$$s0d/stage0_vm" src/xa_compiler_all.aln "(xa-compile-air-obj-opts (xa-obj-read-forms-loop (list \"src/xa_compiler_all.aln\" \"$(COMPILER_MAIN)\") nil) \"aarch64-apple-darwin\" \"$$s0d/stage1.o\" nil \"\" nil nil \"$(MACOS_MINOS)\" nil \"all\" t $(if $(filter -O2,$(DARWIN_COMPILER_OPT)),t,nil) nil nil 4194304)" > /dev/null; \
	fi; \
	$(DARWIN_LINK) "$$s0d/stage1.o" -o build/alien-bootstrap $(DARWIN_LDFLAGS); \
	echo "[OK] build/alien-bootstrap ($$(wc -c < build/alien-bootstrap | tr -d ' ') B)"; \
	rm -f build/alien-compiler
	$(MAKE) NO_CACHE=1 BOOTSTRAP_BIN=build/alien-bootstrap build/alien-compiler
	$(MAKE) NO_CACHE=1 COMPILER=build/alien-compiler tools
else
bootstrap: build src/xa_compiler_all.aln
	@set -eu; s0d=$$(mktemp -d build/.stage0.XXXXXX); \
	trap 'rm -rf -- "$$s0d"' EXIT; trap 'exit 1' HUP INT TERM; \
	PATH="$$HOME/.local/bin:$$PATH" $(CC) -O2 -std=c11 -Wall -Wextra -o "$$s0d/stage0_vm" tools/bootstrap/stage0_vm.c -lm; \
	echo "[Stage-0] compiling src/xa_compiler_all.aln to build/alien-compiler in the C VM (slow; progress every $${ALIEN_HEARTBEAT_SECS:-30}s)..."; \
	sh tools/bootstrap/heartbeat.sh Stage-0 "$$s0d/stage0_vm" --bootstrap src/xa_compiler_all.aln build/alien-compiler
	$(MAKE) NO_CACHE=1 COMPILER=build/alien-compiler tools
endif

# Build stage0_vm into a session-unique scratch dir and run tests/stage0_t15_smoke.aln plus every
# tests/stage0_t18*_parse.aln and tests/stage0_t21*_parse.aln against its expected output, then every
# tests/stage0_t21*_reject_*.aln as a separate negative run that must exit nonzero with its `;; Expected error:` text
# (prints [SKIP] when no C compiler is present).
stage0-smoke:
	@set -eu; PATH="$$HOME/.local/bin:$$PATH"; \
	if ! command -v "$(CC)" >/dev/null 2>&1; then \
		echo "[SKIP] stage0-smoke: cc not found"; \
		exit 0; \
	fi; \
	s0d=$$(mktemp -d "$${TMPDIR:-/tmp}/alien-stage0-smoke.XXXXXX"); \
	trap 'rm -rf -- "$$s0d"' EXIT; trap 'exit 1' HUP INT TERM; \
	$(CC) -O2 -std=c11 -Wall -Wextra -Werror -o "$$s0d/stage0_vm" tools/bootstrap/stage0_vm.c -lm; \
	run_one() { \
		f="$$1"; exp="$${f%.aln}.expected"; \
		if [ -f "$$exp" ]; then \
			want=$$(cat -- "$$exp"); \
		else \
			want=$$(sed -n 's/^;; Expected output: //p' "$$f" | head -n 1); \
		fi; \
		[ -n "$$want" ] || { echo "[FAIL] stage0-smoke: no expected output for $$f" >&2; exit 1; }; \
		got=$$("$$s0d/stage0_vm" "$$f" '(main)'); \
		if [ "$$got" != "$$want" ]; then \
			echo "[FAIL] stage0-smoke: $$f" >&2; \
			echo "  want: $$want" >&2; \
			echo "  got:  $$got" >&2; \
			exit 1; \
		fi; \
		echo "[PASS] stage0-smoke: $$f"; \
	}; \
	run_one tests/stage0_t15_smoke.aln; \
	for f in tests/stage0_t18*_parse.aln tests/stage0_t21*_parse.aln; do \
		[ -f "$$f" ] || continue; \
		run_one "$$f"; \
	done; \
	for f in tests/stage0_t21*_reject_*.aln; do \
		[ -f "$$f" ] || continue; \
		want=$$(sed -n 's/^;; Expected error: //p' "$$f" | head -n 1); \
		[ -n "$$want" ] || { echo "[FAIL] stage0-smoke: no expected error for $$f" >&2; exit 1; }; \
		if got=$$("$$s0d/stage0_vm" "$$f" '(main)' 2>&1); then \
			echo "[FAIL] stage0-smoke: $$f exited 0 (want a nonzero exit with: $$want)" >&2; exit 1; \
		fi; \
		case "$$got" in *"$$want"*) echo "[PASS] stage0-smoke: $$f (rejected)";; \
			*) echo "[FAIL] stage0-smoke: $$f" >&2; echo "  want: $$want" >&2; echo "  got:  $$got" >&2; exit 1;; esac; \
	done

# Check or install optional dev/test/verify/bench host dependencies (supports rootless ~/.local)
check-deps:
	./tools/scripts/setup-deps.sh --check

setup-deps:
	./tools/scripts/setup-deps.sh

# Register the zero-conflict merge driver for the generated files .gitattributes marks merge=alien-derived
# (src/xa_compiler_all.aln, src/xa_air_rt_x64_tmpl*.aln, docs/rendered/*/**). Idempotent, local to this checkout.
setup-git-merge:
	@set -eu; \
	command -v git >/dev/null 2>&1 || { echo "[setup-git-merge] git not found in PATH" >&2; exit 1; }; \
	git rev-parse --git-dir >/dev/null 2>&1 || { echo "[setup-git-merge] not inside a git checkout" >&2; exit 1; }; \
	[ -x tools/scripts/git-merge-derived.sh ] || { echo "[setup-git-merge] tools/scripts/git-merge-derived.sh is missing or not executable" >&2; exit 1; }; \
	git config --local merge.alien-derived.driver 'if [ -x ./tools/scripts/git-merge-derived.sh ]; then ./tools/scripts/git-merge-derived.sh %O %A %B %P; else git merge-file -L ours -L base -L theirs %A %O %B; fi'; \
	git config --local merge.alien-derived.name "Alien generated/derived file resolver (regenerate after merging)"; \
	echo "[setup-git-merge] merge.alien-derived installed in $$(git rev-parse --git-common-dir)/config"; \
	echo "[setup-git-merge] generated files now merge without conflict markers; rerun the regen target the driver names"

clean:
	rm -rf build .xao_cache $(ML_PTXZ_DIR)

# Delete BUILD_CACHE_DIR, XAO_CACHE_DIR and the derived cache. Each one must be a plain directory carrying the
# .alien-cache-marker the Makefile drops. A cache path that is itself a symlink is refused, so its target is never
# deleted; a symlinked parent directory (such as ~/.cache) is fine, as it is for alien-link. "/", $HOME, the working
# tree and any directory containing it are refused after resolving symlinks. The quoted case pattern compares the
# resolved paths literally (no glob or backslash-escape processing).
clean-cache:
	@set -u; $(CACHE_PORTABLE_SH); macros=; \
	if derived=$$(_rp_m "$$DERIVED_CACHE_DIR" 2>/dev/null) && [ "$$derived" != / ]; then macros="$$derived/macros"; fi; \
	cur=$$(pwd -P) || exit 1; home=; \
	if [ -n "$${HOME:-}" ] && [ -d "$$HOME" ]; then home=$$(CDPATH= cd -P -- "$$HOME" && pwd -P) || exit 1; fi; \
	for raw in "$$macros" "$(BUILD_CACHE_DIR)" "$(XAO_CACHE_DIR)" "$$DERIVED_CACHE_DIR"; do \
		[ -n "$$raw" ] || continue; \
		while [ "$$raw" != "/" ] && [ "$$raw" != "$${raw%/}" ]; do raw="$${raw%/}"; done; \
		if [ -L "$$raw" ]; then echo "[clean-cache] refusing '$$raw': it is a symlink, not a plain directory" >&2; continue; fi; \
		[ -e "$$raw" ] || continue; \
		if [ ! -d "$$raw" ]; then echo "[clean-cache] refusing '$$raw': not a plain directory" >&2; continue; fi; \
		case "$$raw" in /*) abs="$$raw";; *) abs="$$cur/$$raw";; esac; \
		d=$$(CDPATH= cd -P "$$abs" && pwd -P) || continue; \
		case "$$cur/" in "$$d"/*) echo "[clean-cache] refusing '$$raw': it contains the working tree" >&2; continue;; esac; \
		if [ "$$d" = "/" ] || [ "$$d" = "$$home" ] || [ "$$d" = "$$cur" ]; then echo "[clean-cache] refusing unsafe cache dir '$$raw'" >&2; continue; fi; \
		if [ -f "$$raw/.alien-cache-marker" ] && [ ! -L "$$raw/.alien-cache-marker" ]; then \
			if rm -rf -- "$$raw" && [ ! -e "$$raw" ]; then echo "[clean-cache] removed $$raw"; else echo "[clean-cache] failed to remove '$$raw'" >&2; fi; \
		else echo "[clean-cache] refusing '$$raw': no .alien-cache-marker; remove it manually if it is really a cache" >&2; fi; \
	done
