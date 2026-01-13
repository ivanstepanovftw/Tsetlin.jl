;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; FUNCTION: check_clause (Inference Hot Path)
; Это цикл, который делает 32 млн предсказаний/сек
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
	.text
	.file	"check_clause"
	.section	.rodata.cst32,"aM",@progbits,32
	.p2align	5, 0x0                          # -- Begin function julia_check_clause_1070
.LCPI0_0:
	.zero	32,15
.LCPI0_1:
	.byte	0                               # 0x0
	.byte	1                               # 0x1
	.byte	1                               # 0x1
	.byte	2                               # 0x2
	.byte	1                               # 0x1
	.byte	2                               # 0x2
	.byte	2                               # 0x2
	.byte	3                               # 0x3
	.byte	1                               # 0x1
	.byte	2                               # 0x2
	.byte	2                               # 0x2
	.byte	3                               # 0x3
	.byte	2                               # 0x2
	.byte	3                               # 0x3
	.byte	3                               # 0x3
	.byte	4                               # 0x4
	.byte	0                               # 0x0
	.byte	1                               # 0x1
	.byte	1                               # 0x1
	.byte	2                               # 0x2
	.byte	1                               # 0x1
	.byte	2                               # 0x2
	.byte	2                               # 0x2
	.byte	3                               # 0x3
	.byte	1                               # 0x1
	.byte	2                               # 0x2
	.byte	2                               # 0x2
	.byte	3                               # 0x3
	.byte	2                               # 0x2
	.byte	3                               # 0x3
	.byte	3                               # 0x3
	.byte	4                               # 0x4
	.section	.ltext,"axl",@progbits
	.globl	julia_check_clause_1070
	.p2align	4, 0x90
	.type	julia_check_clause_1070,@function
julia_check_clause_1070:                # @julia_check_clause_1070
; Function Signature: check_clause(Tsetlin.TMClassifier{Bool, 4, 1, Tsetlin.TATeam{UInt8}}, Tsetlin.TMInput, Base.SubArray{UInt64, 1, Array{UInt64, 2}, Tuple{Base.Slice{Base.OneTo{Int64}}, Int64}, true}, Base.SubArray{UInt64, 1, Array{UInt64, 2}, Tuple{Base.Slice{Base.OneTo{Int64}}, Int64}, true}, Int64)
# %bb.0:                                # %top
	#DEBUG_VALUE: check_clause:tm <- [$rdi+0]
	#DEBUG_VALUE: check_clause:x <- [$rsi+0]
	#DEBUG_VALUE: check_clause:literals <- [$rdx+0]
	#DEBUG_VALUE: check_clause:literals_inverted <- [$r8+0]
	push	rbp
	mov	rsi, qword ptr [rsi]
	mov	rcx, qword ptr [rcx]
	mov	rdi, qword ptr [r9]
	mov	rdx, qword ptr [rdx + 24]
	mov	r8, qword ptr [r8 + 24]
	mov	rbp, rsp
	#DEBUG_VALUE: check_clause:literals_sum_clamp <- [DW_OP_plus_uconst 16] [$rbp+0]
	mov	rax, qword ptr [rbp + 16]
	mov	rsi, qword ptr [rsi + 8]
	mov	rcx, qword ptr [rcx]
	mov	rdi, qword ptr [rdi]
	vmovdqu	ymm0, ymmword ptr [rsi]
	vpandn	ymm1, ymm0, ymmword ptr [rcx + 8*rdx]
	vpand	ymm0, ymm0, ymmword ptr [rdi + 8*r8]
	movabs	rcx, offset .LCPI0_0
	vpor	ymm0, ymm0, ymm1
	vmovdqa	ymm1, ymmword ptr [rcx]
	movabs	rcx, offset .LCPI0_1
	vmovdqa	ymm3, ymmword ptr [rcx]
	vpand	ymm2, ymm0, ymm1
	vpsrlw	ymm0, ymm0, 4
	vpand	ymm0, ymm0, ymm1
	vpshufb	ymm2, ymm3, ymm2
	vpxor	xmm1, xmm1, xmm1
	vpshufb	ymm0, ymm3, ymm0
	vpaddb	ymm0, ymm0, ymm2
	vpsadbw	ymm0, ymm0, ymm1
	vextracti128	xmm1, ymm0, 1
	vpaddq	xmm0, xmm0, xmm1
	vpshufd	xmm1, xmm0, 238                 # xmm1 = xmm0[2,3,2,3]
	vpaddq	xmm0, xmm0, xmm1
	vmovq	rcx, xmm0
	sub	rax, rcx
	mov	rcx, rax
	sar	rcx, 63
	andn	rax, rcx, rax
	pop	rbp
	vzeroupper
	ret
.Lfunc_end0:
	.size	julia_check_clause_1070, .Lfunc_end0-julia_check_clause_1070
                                        # -- End function
	.section	".note.GNU-stack","",@progbits



;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; FUNCTION: aux_update (Training Hot Path)
; Битовая магия обновления весов
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
	.text
	.file	"aux_update"
	.section	.rodata.cst32,"aM",@progbits,32
	.p2align	5, 0x0                          # -- Begin function julia_aux_update_1082
.LCPI0_0:
	.quad	0                               # 0x0
	.quad	1                               # 0x1
	.quad	2                               # 0x2
	.quad	3                               # 0x3
	.section	.rodata.cst8,"aM",@progbits,8
	.p2align	3, 0x0
.LCPI0_1:
	.quad	4                               # 0x4
.LCPI0_2:
	.quad	1                               # 0x1
.LCPI0_3:
	.quad	-9223372036854775808            # 0x8000000000000000
.LCPI0_4:
	.quad	-9223372036854775745            # 0x800000000000003f
.LCPI0_5:
	.quad	8                               # 0x8
	.section	.ltext,"axl",@progbits
	.globl	julia_aux_update_1082
	.p2align	4, 0x90
	.type	julia_aux_update_1082,@function
julia_aux_update_1082:                  # @julia_aux_update_1082
; Function Signature: aux_update(Tsetlin.TMClassifier{Bool, 4, 1, Tsetlin.TATeam{UInt8}}, Tsetlin.TATeam{UInt8}, Int64, Base.SubArray{UInt8, 1, Array{UInt8, 2}, Tuple{Base.Slice{Base.OneTo{Int64}}, Int64}, true}, Base.SubArray{UInt8, 1, Array{UInt8, 2}, Tuple{Base.Slice{Base.OneTo{Int64}}, Int64}, true}, Base.SubArray{UInt64, 1, Array{UInt64, 2}, Tuple{Base.Slice{Base.OneTo{Int64}}, Int64}, true}, Base.SubArray{UInt64, 1, Array{UInt64, 2}, Tuple{Base.Slice{Base.OneTo{Int64}}, Int64}, true}, Memory{Int64}, Memory{Int64}, Base.SubArray{UInt64, 1, Array{UInt64, 2}, Tuple{Base.Slice{Base.OneTo{Int64}}, Int64}, true})
# %bb.0:                                # %top
	#DEBUG_VALUE: aux_update:tm <- [$rdi+0]
	#DEBUG_VALUE: aux_update:ta <- [$rsi+0]
	#DEBUG_VALUE: aux_update:j <- $rdx
	#DEBUG_VALUE: aux_update:c <- [$rcx+0]
	#DEBUG_VALUE: aux_update:ci <- [$r9+0]
	push	rbp
	mov	rbp, rsp
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbx
	and	rsp, -32
	sub	rsp, 224
	#DEBUG_VALUE: aux_update:literals <- [DW_OP_plus_uconst 24] [$rbp+0]
	#DEBUG_VALUE: aux_update:literals_inverted <- [DW_OP_plus_uconst 40] [$rbp+0]
	#DEBUG_VALUE: aux_update:literals_sum <- [DW_OP_plus_uconst 56] [$rbp+0]
	#DEBUG_VALUE: aux_update:literals_sum_clamp <- [DW_OP_plus_uconst 64] [$rbp+0]
	#DEBUG_VALUE: aux_update:literals_idx <- [DW_OP_plus_uconst 72] [$rbp+0]
	mov	r8, qword ptr [r8]
	mov	rbx, qword ptr [rbp + 16]
	mov	rax, qword ptr [rbp + 24]
	mov	qword ptr [rsp], rdx            # 8-byte Spill
	mov	rdx, qword ptr [rbp + 80]
	mov	r11, qword ptr [rbp + 32]
	mov	r14, -193
	add	r14, qword ptr [rsi + 112]
	mov	r15, -1
	mov	r10, qword ptr [rbp + 48]
	movzx	esi, byte ptr [rsi + 120]
	mov	rcx, qword ptr [rcx + 24]
	vpcmpeqd	xmm4, xmm4, xmm4
	mov	qword ptr [rsp + 64], r8        # 8-byte Spill
	mov	r8, qword ptr [rbx]
	mov	rdx, qword ptr [rdx]
	mov	rax, qword ptr [rax + 24]
	cmovns	r15, r14
	movabs	r14, offset .LCPI0_0
	mov	r10, qword ptr [r10]
	vmovd	xmm6, esi
	mov	qword ptr [rsp + 24], rcx       # 8-byte Spill
	vmovaps	ymm0, ymmword ptr [r14]
	movabs	r14, offset .LCPI0_1
	inc	r15
	vpbroadcastb	xmm6, xmm6
	vpbroadcastq	ymm13, qword ptr [r14]
	movabs	r14, offset .LCPI0_2
	mov	qword ptr [rsp + 104], r15      # 8-byte Spill
	vpbroadcastq	ymm15, qword ptr [r14]
	movabs	r14, offset .LCPI0_3
	mov	qword ptr [rsp + 56], r8        # 8-byte Spill
	mov	r8, qword ptr [r11]
	mov	qword ptr [rsp + 48], rdx       # 8-byte Spill
	mov	rdx, qword ptr [rdi + 48]
	mov	qword ptr [rsp + 96], rax       # 8-byte Spill
	mov	rdi, qword ptr [rbp + 40]
	xor	r11d, r11d
	vmovaps	ymmword ptr [rsp + 128], ymm0   # 32-byte Spill
	vpbroadcastq	ymm0, qword ptr [r14]
	movabs	r14, offset .LCPI0_4
	mov	rax, qword ptr [r8]
	vpbroadcastq	ymm7, qword ptr [r14]
	movabs	r14, offset .LCPI0_5
	mov	qword ptr [rsp + 32], rdx       # 8-byte Spill
	mov	rdx, qword ptr [r9 + 24]
	mov	r9, qword ptr [r10]
	mov	r10d, 1
	xor	r8d, r8d
	vpbroadcastq	ymm2, qword ptr [r14]
	#APP
	mov	r14, qword ptr fs:[0]
	#NO_APP
	mov	r14, qword ptr [r14 - 8]
	mov	qword ptr [rsp + 88], rax       # 8-byte Spill
	mov	rax, qword ptr [rdi + 24]
	mov	rdi, qword ptr [rbp + 72]
	mov	qword ptr [rsp + 72], r9        # 8-byte Spill
	mov	qword ptr [rsp + 16], rdx       # 8-byte Spill
	lea	r9, [rdx + 4]
	mov	edx, 1
	mov	qword ptr [rsp + 8], r14        # 8-byte Spill
	lea	r14, [rcx + 4]
	xor	ecx, ecx
	vmovdqa	ymmword ptr [rsp + 160], ymm0   # 32-byte Spill
	mov	qword ptr [rsp + 80], rax       # 8-byte Spill
	mov	rax, qword ptr [rdi + 24]
	mov	qword ptr [rsp + 40], rax       # 8-byte Spill
	.p2align	4, 0x90
.LBB0_1:                                # %L6
                                        # =>This Loop Header: Depth=1
                                        #     Child Loop BB0_6 Depth 2
                                        #     Child Loop BB0_9 Depth 2
	cmp	r10, 4
	mov	r15d, 64
	mov	qword ptr [rsp + 120], r9       # 8-byte Spill
	mov	qword ptr [rsp + 112], r14      # 8-byte Spill
	cmove	r15, qword ptr [rsp + 104]      # 8-byte Folded Reload
	test	r15, r15
	jle	.LBB0_2
# %bb.3:                                # %L37.preheader
                                        #   in Loop: Header=BB0_1 Depth=1
	mov	rax, qword ptr [rsp + 64]       # 8-byte Reload
	mov	rdi, qword ptr [rsp + 56]       # 8-byte Reload
	mov	rax, qword ptr [rax]
	mov	rbx, qword ptr [rdi]
	cmp	r15, 8
	jae	.LBB0_5
# %bb.4:                                #   in Loop: Header=BB0_1 Depth=1
	xor	r13d, r13d
	xor	r14d, r14d
	xor	edi, edi
	jmp	.LBB0_8
	.p2align	4, 0x90
.LBB0_2:                                #   in Loop: Header=BB0_1 Depth=1
	xor	edi, edi
	xor	r14d, r14d
	jmp	.LBB0_10
	.p2align	4, 0x90
.LBB0_5:                                # %vector.ph
                                        #   in Loop: Header=BB0_1 Depth=1
	vmovdqa	ymm11, ymmword ptr [rsp + 128]  # 32-byte Reload
	movabs	rdi, 9223372036854775800
	mov	r13, r15
	add	r14, rax
	vpxor	xmm9, xmm9, xmm9
	xor	r12d, r12d
	vpxor	xmm12, xmm12, xmm12
	vpxor	xmm8, xmm8, xmm8
	vpxor	xmm10, xmm10, xmm10
	and	r13, rdi
	lea	rdi, [rbx + r9]
	.p2align	4, 0x90
.LBB0_6:                                # %vector.body
                                        #   Parent Loop BB0_1 Depth=1
                                        # =>  This Inner Loop Header: Depth=2
	vmovdqa	ymm1, ymmword ptr [rsp + 160]   # 32-byte Reload
	vmovdqa	ymm5, ymm13
	vpaddq	ymm13, ymm11, ymm13
	vpsllvq	ymm14, ymm15, ymm11
	vpsllvq	ymm3, ymm15, ymm13
	vpxor	ymm0, ymm11, ymm1
	vpxor	ymm13, ymm13, ymm1
	vmovd	xmm1, dword ptr [r14 + r12]     # xmm1 = mem[0],zero,zero,zero
	vpaddq	ymm11, ymm11, ymm2
	vpcmpgtq	ymm0, ymm0, ymm7
	vpcmpgtq	ymm13, ymm13, ymm7
	vpandn	ymm0, ymm0, ymm14
	vmovd	xmm14, dword ptr [r14 + r12 - 4] # xmm14 = mem[0],zero,zero,zero
	vpandn	ymm13, ymm13, ymm3
	vpminub	xmm1, xmm6, xmm1
	vpcmpeqb	xmm1, xmm6, xmm1
	vpminub	xmm14, xmm14, xmm6
	vpxor	xmm1, xmm1, xmm4
	vpcmpeqb	xmm14, xmm14, xmm6
	vpmovsxbq	ymm1, xmm1
	vpxor	xmm14, xmm14, xmm4
	vpmovsxbq	ymm14, xmm14
	vpandn	ymm1, ymm1, ymm13
	vpor	ymm12, ymm12, ymm1
	vmovd	xmm1, dword ptr [rdi + r12 - 4] # xmm1 = mem[0],zero,zero,zero
	vpandn	ymm14, ymm14, ymm0
	vpor	ymm9, ymm14, ymm9
	vmovd	xmm14, dword ptr [rdi + r12]    # xmm14 = mem[0],zero,zero,zero
	add	r12, 8
	vpminub	xmm1, xmm6, xmm1
	vpcmpeqb	xmm1, xmm6, xmm1
	vpminub	xmm14, xmm14, xmm6
	vpxor	xmm1, xmm1, xmm4
	vpcmpeqb	xmm14, xmm14, xmm6
	vpmovsxbq	ymm1, xmm1
	vpxor	xmm14, xmm14, xmm4
	vpmovsxbq	ymm14, xmm14
	vpandn	ymm0, ymm1, ymm0
	vpor	ymm8, ymm8, ymm0
	vpandn	ymm0, ymm14, ymm13
	vmovdqa	ymm13, ymm5
	vpor	ymm10, ymm10, ymm0
	cmp	r13, r12
	jne	.LBB0_6
# %bb.7:                                # %middle.block
                                        #   in Loop: Header=BB0_1 Depth=1
	vpor	ymm0, ymm12, ymm9
	vextracti128	xmm1, ymm0, 1
	vpor	xmm0, xmm0, xmm1
	vpshufd	xmm1, xmm0, 238                 # xmm1 = xmm0[2,3,2,3]
	vpor	xmm0, xmm0, xmm1
	vmovq	r14, xmm0
	vpor	ymm0, ymm10, ymm8
	vextracti128	xmm1, ymm0, 1
	vpor	xmm0, xmm0, xmm1
	vpshufd	xmm1, xmm0, 238                 # xmm1 = xmm0[2,3,2,3]
	vpor	xmm0, xmm0, xmm1
	vmovq	rdi, xmm0
	cmp	r15, r13
	je	.LBB0_10
.LBB0_8:                                # %scalar.ph
                                        #   in Loop: Header=BB0_1 Depth=1
	add	rbx, qword ptr [rsp + 16]       # 8-byte Folded Reload
	add	rax, qword ptr [rsp + 24]       # 8-byte Folded Reload
	.p2align	4, 0x90
.LBB0_9:                                # %L42
                                        #   Parent Loop BB0_1 Depth=1
                                        # =>  This Inner Loop Header: Depth=2
	shlx	r9, rdx, r13
	cmp	r13, 64
	cmovae	r9, r8
	cmp	sil, byte ptr [rax + r13]
	mov	r12, r9
	cmova	r12, r8
	or	r14, r12
	cmp	sil, byte ptr [rbx + r13]
	cmova	r9, r8
	inc	r13
	or	rdi, r9
	cmp	r15, r13
	jne	.LBB0_9
.LBB0_10:                               # %L189
                                        #   in Loop: Header=BB0_1 Depth=1
	popcnt	rax, rdi
	popcnt	r9, r14
	mov	rbx, qword ptr [rsp + 96]       # 8-byte Reload
	add	rcx, rax
	add	rcx, r9
	mov	r9, qword ptr [rsp + 88]        # 8-byte Reload
	lea	rax, [rbx + r10]
	mov	qword ptr [r9 + 8*rax - 8], r14
	mov	r9, qword ptr [rsp + 80]        # 8-byte Reload
	or	r14, rdi
	lea	rax, [r9 + r10]
	mov	r9, qword ptr [rsp + 72]        # 8-byte Reload
	mov	qword ptr [r9 + 8*rax - 8], rdi
	lea	eax, [r10 - 1]
	mov	edi, 0
	shlx	rax, rdx, rax
	cmovne	rdi, rax
	or	r11, rdi
	cmp	r10, 4
	je	.LBB0_12
# %bb.11:                               # %L337
                                        #   in Loop: Header=BB0_1 Depth=1
	mov	r9, qword ptr [rsp + 120]       # 8-byte Reload
	mov	r14, qword ptr [rsp + 112]      # 8-byte Reload
	add	qword ptr [rsp + 16], 64        # 8-byte Folded Spill
	add	qword ptr [rsp + 24], 64        # 8-byte Folded Spill
	inc	r10
	add	r9, 64
	add	r14, 64
	jmp	.LBB0_1
.LBB0_12:                               # %L349
	mov	rax, qword ptr [rsp + 48]       # 8-byte Reload
	mov	rdx, qword ptr [rsp + 40]       # 8-byte Reload
	mov	rsi, qword ptr [rbp + 56]
	mov	rax, qword ptr [rax]
	mov	qword ptr [rax + 8*rdx], r11
	mov	rdx, qword ptr [rsp]            # 8-byte Reload
	mov	rax, qword ptr [rsi]
	mov	r14, qword ptr [rsi + 8]
	lea	rdx, [rax + rdx - 1]
	lea	rsi, [rax + rax]
	cmp	rdx, rsi
	jae	.LBB0_19
# %bb.13:                               # %L349
	mov	rdx, qword ptr [rsp]            # 8-byte Reload
	lea	rsi, [8*rax]
	lea	rdx, [8*rdx - 8]
	cmp	rdx, rsi
	jae	.LBB0_19
# %bb.14:                               # %idxend
	mov	r15, qword ptr [rbp + 64]
	test	rax, rax
	je	.LBB0_20
# %bb.15:                               # %load
	mov	rax, qword ptr [rsp]            # 8-byte Reload
	mov	qword ptr [r14 + rdx], rcx
	mov	rbx, qword ptr [r15 + 8]
	lea	rsi, [rax - 1]
	mov	rax, qword ptr [r15]
	lea	rdi, [rax + rax]
	add	rsi, rax
	cmp	rsi, rdi
	jae	.LBB0_21
# %bb.16:                               # %load
	lea	rsi, [8*rax]
	cmp	rdx, rsi
	jae	.LBB0_21
# %bb.17:                               # %idxend122
	test	rax, rax
	je	.LBB0_22
# %bb.18:                               # %load126
	mov	rsi, qword ptr [rsp + 32]       # 8-byte Reload
	cmp	rcx, rsi
	mov	rax, rsi
	cmovl	rax, rcx
	test	rcx, rcx
	cmovle	rax, rsi
	mov	qword ptr [rbx + rdx], rax
	lea	rsp, [rbp - 40]
	pop	rbx
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	pop	rbp
	vzeroupper
	ret
.LBB0_19:                               # %oob
	mov	rax, qword ptr [rsp + 8]        # 8-byte Reload
	movabs	rbx, 140407253478304
	mov	esi, 408
	mov	edx, 32
	mov	rcx, rbx
	mov	rdi, qword ptr [rax + 16]
	movabs	rax, offset ijl_gc_small_alloc
	vzeroupper
	call	rax
	mov	rcx, qword ptr [rbp + 56]
	mov	rsi, qword ptr [rsp]            # 8-byte Reload
	mov	qword ptr [rax - 8], rbx
	mov	qword ptr [rax], r14
	mov	rdi, rax
	mov	qword ptr [rax + 8], rcx
	movabs	rcx, offset ijl_bounds_error_int
	call	rcx
.LBB0_20:                               # %oob98
	mov	rdi, qword ptr [rbp + 56]
	movabs	rax, offset ijl_bounds_error_int
	mov	esi, 1
	vzeroupper
	call	rax
.LBB0_21:                               # %oob117
	mov	rax, qword ptr [rsp + 8]        # 8-byte Reload
	movabs	r14, 140407253478304
	mov	esi, 408
	mov	edx, 32
	mov	rcx, r14
	mov	rdi, qword ptr [rax + 16]
	movabs	rax, offset ijl_gc_small_alloc
	vzeroupper
	call	rax
	mov	rsi, qword ptr [rsp]            # 8-byte Reload
	movabs	rcx, offset ijl_bounds_error_int
	mov	qword ptr [rax - 8], r14
	mov	qword ptr [rax], rbx
	mov	rdi, rax
	mov	qword ptr [rax + 8], r15
	call	rcx
.LBB0_22:                               # %oob125
	movabs	rax, offset ijl_bounds_error_int
	mov	esi, 1
	mov	rdi, r15
	vzeroupper
	call	rax
.Lfunc_end0:
	.size	julia_aux_update_1082, .Lfunc_end0-julia_aux_update_1082
                                        # -- End function
.set ".L+Core.GenericMemoryRef#1087.jit", 140407253478304
	.size	".L+Core.GenericMemoryRef#1087.jit", 8
	.section	".note.GNU-stack","",@progbits
