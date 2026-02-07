; Native Assembly (Intel) for internal #predict#12 (bypassing wrapper)
	.text
	.file	"#predict#12"
	.section	.ltext,"axl",@progbits
	.globl	"julia_#predict#12_14021"       # -- Begin function julia_#predict#12_14021
	.p2align	4, 0x90
	.type	"julia_#predict#12_14021",@function
"julia_#predict#12_14021":              # @"julia_#predict#12_14021"
; Function Signature: var"#predict#12"(Bool, typeof(Tsetlin.predict), Tsetlin.TMClassifier{Int8, 49, 1, Base.Dict{Int8, Tsetlin.TATeam{UInt8}}}, Tsetlin.TMInput)
# %bb.0:                                # %top
	#DEBUG_VALUE: #predict#12:index <- $edi
	#DEBUG_VALUE: #predict#12:tm <- [$rsi+0]
	#DEBUG_VALUE: #predict#12:x <- [$rdx+0]
	push	rbp
	mov	rbp, rsp
	push	r15
	push	r14
	push	r13
	push	r12
	push	rbx
	sub	rsp, 40
	mov	r13, qword ptr [rsi + 80]
	mov	r8, rdx
	mov	r15b, -128
	mov	rdx, qword ptr [r13]
	mov	rax, qword ptr [r13 + 48]
	mov	rcx, qword ptr [rdx]
	cmp	rax, rcx
	jg	.LBB0_4
# %bb.1:                                # %L26.preheader
	mov	rdx, qword ptr [rdx + 8]
	inc	rcx
	mov	r9, rsi
	.p2align	4, 0x90
.LBB0_2:                                # %L26
                                        # =>This Inner Loop Header: Depth=1
	cmp	byte ptr [rdx + rax - 1], 0
	js	.LBB0_5
# %bb.3:                                # %L40
                                        #   in Loop: Header=BB0_2 Depth=1
	inc	rax
	cmp	rcx, rax
	jne	.LBB0_2
	jmp	.LBB0_4
.LBB0_5:                                # %L52
	test	rax, rax
	je	.LBB0_4
# %bb.6:                                # %L56
	mov	rcx, qword ptr [r13 + 16]
	mov	rcx, qword ptr [rcx + 8]
	mov	rcx, qword ptr [rcx + 8*rax - 8]
	test	rcx, rcx
	je	.LBB0_16
# %bb.7:                                # %L77
	mov	rdx, qword ptr [r13 + 8]
	movabs	r10, 9223372036854775807
	lea	rsi, [rax + 1]
	xor	r12d, r12d
	mov	r15b, -128
	mov	qword ptr [rbp - 56], r9        # 8-byte Spill
	mov	rdx, qword ptr [rdx + 8]
	add	rdx, rax
	cmp	rax, r10
	lea	rax, [r10 + 1]
	movabs	r10, offset "j_#vote#4_14023"
	cmovne	r12, rsi
	movzx	esi, dil
	lea	rdi, [rbp - 80]
	mov	dword ptr [rbp - 44], esi       # 4-byte Spill
.LBB0_8:                                # %L79
                                        # =>This Loop Header: Depth=1
                                        #     Child Loop BB0_10 Depth 2
	movzx	edx, byte ptr [rdx - 1]
	mov	qword ptr [rbp - 64], rax       # 8-byte Spill
	mov	r14, r8
	mov	rbx, r10
	mov	dword ptr [rbp - 48], edx       # 4-byte Spill
	mov	rdx, r9
	call	r10
	mov	rax, qword ptr [rbp - 80]
	mov	rcx, qword ptr [rbp - 64]       # 8-byte Reload
	mov	rdx, qword ptr [r13]
	movzx	r15d, r15b
	sub	rax, qword ptr [rbp - 72]
	cmp	rcx, rax
	cmovg	rax, rcx
	cmovl	r15d, dword ptr [rbp - 48]      # 4-byte Folded Reload
	mov	rcx, qword ptr [rdx]
	cmp	r12, rcx
	jg	.LBB0_4
# %bb.9:                                # %L117.preheader
                                        #   in Loop: Header=BB0_8 Depth=1
	mov	rdx, qword ptr [rdx + 8]
	mov	r9, qword ptr [rbp - 56]        # 8-byte Reload
	inc	rcx
	mov	r8, r14
	mov	r10, rbx
	.p2align	4, 0x90
.LBB0_10:                               # %L117
                                        #   Parent Loop BB0_8 Depth=1
                                        # =>  This Inner Loop Header: Depth=2
	cmp	byte ptr [rdx + r12 - 1], 0
	js	.LBB0_12
# %bb.11:                               # %L131
                                        #   in Loop: Header=BB0_10 Depth=2
	inc	r12
	cmp	rcx, r12
	jne	.LBB0_10
	jmp	.LBB0_4
.LBB0_12:                               # %L143
                                        #   in Loop: Header=BB0_8 Depth=1
	test	r12, r12
	je	.LBB0_4
# %bb.13:                               # %L147
                                        #   in Loop: Header=BB0_8 Depth=1
	mov	rcx, qword ptr [r13 + 16]
	mov	rcx, qword ptr [rcx + 8]
	mov	rcx, qword ptr [rcx + 8*r12 - 8]
	test	rcx, rcx
	je	.LBB0_15
# %bb.14:                               # %L168
                                        #   in Loop: Header=BB0_8 Depth=1
	mov	rdx, qword ptr [r13 + 8]
	movabs	rdi, 9223372036854775807
	lea	rsi, [r12 + 1]
	mov	rdx, qword ptr [rdx + 8]
	add	rdx, r12
	cmp	rdi, r12
	mov	r12d, 0
	lea	rdi, [rbp - 80]
	cmovne	r12, rsi
	mov	esi, dword ptr [rbp - 44]       # 4-byte Reload
	jmp	.LBB0_8
.LBB0_4:                                # %L171
	mov	eax, r15d
	add	rsp, 40
	pop	rbx
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	pop	rbp
	ret
.LBB0_16:                               # %fail98
	movabs	rax, offset jl_undefref_exception
	mov	rdi, qword ptr [rax]
	movabs	rax, offset ijl_throw
	call	rax
.LBB0_15:                               # %fail
	movabs	rax, offset jl_undefref_exception
	mov	rdi, qword ptr [rax]
	movabs	rax, offset ijl_throw
	call	rax
.Lfunc_end0:
	.size	"julia_#predict#12_14021", .Lfunc_end0-"julia_#predict#12_14021"
                                        # -- End function
	.section	".note.GNU-stack","",@progbits
