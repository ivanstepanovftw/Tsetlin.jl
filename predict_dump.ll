; LLVM IR for internal #predict#12 (bypassing wrapper)
; Function Signature: var"#predict#12"(Bool, typeof(Tsetlin.predict), Tsetlin.TMClassifier{Int8, 49, 1, Base.Dict{Int8, Tsetlin.TATeam{UInt8}}}, Tsetlin.TMInput)
define i8 @"julia_#predict#12_13932"(i8 zeroext %"index::Bool", ptr noundef nonnull align 8 dereferenceable(88) %"tm::TMClassifier", ptr noundef nonnull align 8 dereferenceable(16) %"x::TMInput") #0 {
top:
  %sret_box = alloca [2 x i64], align 8
  %"tm::TMClassifier.clauses_ptr" = getelementptr inbounds i8, ptr %"tm::TMClassifier", i64 80
  %"tm::TMClassifier.clauses" = load atomic ptr, ptr %"tm::TMClassifier.clauses_ptr" unordered, align 8
  %"tm::TMClassifier.clauses.idxfloor_ptr" = getelementptr inbounds i8, ptr %"tm::TMClassifier.clauses", i64 48
  %"tm::TMClassifier.clauses.idxfloor" = load i64, ptr %"tm::TMClassifier.clauses.idxfloor_ptr", align 8
  %"tm::TMClassifier.clauses.slots" = load atomic ptr, ptr %"tm::TMClassifier.clauses" unordered, align 8
  %.unbox = load i64, ptr %"tm::TMClassifier.clauses.slots", align 8
  %.not = icmp sgt i64 %"tm::TMClassifier.clauses.idxfloor", %.unbox
  br i1 %.not, label %L171, label %L26.preheader

L26.preheader:                                    ; preds = %top
  %memory_data_ptr = getelementptr inbounds { i64, ptr }, ptr %"tm::TMClassifier.clauses.slots", i64 0, i32 1
  %memoryref_data = load ptr, ptr %memory_data_ptr, align 8
  %invariant.gep = getelementptr i8, ptr %memoryref_data, i64 -1
  br label %L26

L26:                                              ; preds = %L40, %L26.preheader
  %value_phi4 = phi i64 [ %2, %L40 ], [ %"tm::TMClassifier.clauses.idxfloor", %L26.preheader ]
  %gep = getelementptr i8, ptr %invariant.gep, i64 %value_phi4
  %0 = load i8, ptr %gep, align 1
  %1 = icmp sgt i8 %0, -1
  br i1 %1, label %L40, label %L52

L40:                                              ; preds = %L26
  %.not119.not = icmp eq i64 %value_phi4, %.unbox
  %2 = add i64 %value_phi4, 1
  br i1 %.not119.not, label %L171, label %L26

L52:                                              ; preds = %L26
  %.not120.not = icmp eq i64 %value_phi4, 0
  br i1 %.not120.not, label %L171, label %L56

L56:                                              ; preds = %L52
  %"tm::TMClassifier.clauses.vals_ptr85" = getelementptr inbounds i8, ptr %"tm::TMClassifier.clauses", i64 16
  %memoryref_mem94 = load atomic ptr, ptr %"tm::TMClassifier.clauses.vals_ptr85" unordered, align 8
  %memory_data_ptr86 = getelementptr inbounds { i64, ptr }, ptr %memoryref_mem94, i64 0, i32 1
  %memoryref_data88 = load ptr, ptr %memory_data_ptr86, align 8
  %memoryref_offset90 = shl i64 %value_phi4, 3
  %3 = getelementptr i8, ptr %memoryref_data88, i64 %memoryref_offset90
  %memoryref_data96 = getelementptr i8, ptr %3, i64 -8
  %4 = load atomic ptr, ptr %memoryref_data96 unordered, align 8
  %.not121 = icmp eq ptr %4, null
  br i1 %.not121, label %fail98, label %L77

L77:                                              ; preds = %L56
  %"tm::TMClassifier.clauses.keys_ptr73" = getelementptr inbounds i8, ptr %"tm::TMClassifier.clauses", i64 8
  %memoryref_mem82 = load atomic ptr, ptr %"tm::TMClassifier.clauses.keys_ptr73" unordered, align 8
  %memory_data_ptr74 = getelementptr inbounds { i64, ptr }, ptr %memoryref_mem82, i64 0, i32 1
  %memoryref_data76 = load ptr, ptr %memory_data_ptr74, align 8
  %5 = getelementptr i8, ptr %memoryref_data76, i64 %value_phi4
  %.not122 = icmp eq i64 %value_phi4, 9223372036854775807
  %6 = add i64 %value_phi4, 1
  %value_phi100 = select i1 %.not122, i64 0, i64 %6
  %"sret_box[2]_ptr" = getelementptr inbounds i8, ptr %sret_box, i64 8
  br label %L79

L79:                                              ; preds = %L168, %L77
  %.pn = phi ptr [ %5, %L77 ], [ %13, %L168 ]
  %value_phi15 = phi ptr [ %4, %L77 ], [ %12, %L168 ]
  %value_phi16 = phi i64 [ %value_phi100, %L77 ], [ %value_phi69, %L168 ]
  %value_phi17 = phi i8 [ -128, %L77 ], [ %value_phi17.value_phi14, %L168 ]
  %value_phi18 = phi i64 [ -9223372036854775808, %L77 ], [ %value_phi18., %L168 ]
  %value_phi14.in = getelementptr i8, ptr %.pn, i64 -1
  %value_phi14 = load i8, ptr %value_phi14.in, align 1
  call void @"j_#vote#4_13934"(ptr noalias nocapture noundef nonnull sret([2 x i64]) %sret_box, i8 zeroext %"index::Bool", ptr nonnull %"tm::TMClassifier", ptr nonnull %value_phi15, ptr nonnull %"x::TMInput")
  %sret_box.unbox = load i64, ptr %sret_box, align 8
  %"sret_box[2]_ptr.unbox" = load i64, ptr %"sret_box[2]_ptr", align 8
  %7 = sub i64 %sret_box.unbox, %"sret_box[2]_ptr.unbox"
  %.not123 = icmp slt i64 %value_phi18, %7
  %value_phi17.value_phi14 = select i1 %.not123, i8 %value_phi14, i8 %value_phi17
  %value_phi18. = call i64 @llvm.smax.i64(i64 %value_phi18, i64 %7)
  %"tm::TMClassifier.clauses.slots21" = load atomic ptr, ptr %"tm::TMClassifier.clauses" unordered, align 8
  %.unbox22 = load i64, ptr %"tm::TMClassifier.clauses.slots21", align 8
  %.not124 = icmp sgt i64 %value_phi16, %.unbox22
  br i1 %.not124, label %L171, label %L117.preheader

L117.preheader:                                   ; preds = %L79
  %memory_data_ptr30 = getelementptr inbounds { i64, ptr }, ptr %"tm::TMClassifier.clauses.slots21", i64 0, i32 1
  %memoryref_data32 = load ptr, ptr %memory_data_ptr30, align 8
  %invariant.gep151 = getelementptr i8, ptr %memoryref_data32, i64 -1
  br label %L117

L117:                                             ; preds = %L131, %L117.preheader
  %value_phi27 = phi i64 [ %10, %L131 ], [ %value_phi16, %L117.preheader ]
  %gep152 = getelementptr i8, ptr %invariant.gep151, i64 %value_phi27
  %8 = load i8, ptr %gep152, align 1
  %9 = icmp sgt i8 %8, -1
  br i1 %9, label %L131, label %L143

L131:                                             ; preds = %L117
  %.not127.not.not = icmp eq i64 %value_phi27, %.unbox22
  %10 = add i64 %value_phi27, 1
  br i1 %.not127.not.not, label %L171, label %L117

L143:                                             ; preds = %L117
  %.not128.not.not = icmp eq i64 %value_phi27, 0
  br i1 %.not128.not.not, label %L171, label %L147

L147:                                             ; preds = %L143
  %memoryref_mem66 = load atomic ptr, ptr %"tm::TMClassifier.clauses.vals_ptr85" unordered, align 8
  %memory_data_ptr58 = getelementptr inbounds { i64, ptr }, ptr %memoryref_mem66, i64 0, i32 1
  %memoryref_data60 = load ptr, ptr %memory_data_ptr58, align 8
  %memoryref_offset62 = shl i64 %value_phi27, 3
  %11 = getelementptr i8, ptr %memoryref_data60, i64 %memoryref_offset62
  %memoryref_data68 = getelementptr i8, ptr %11, i64 -8
  %12 = load atomic ptr, ptr %memoryref_data68 unordered, align 8
  %.not129.not = icmp eq ptr %12, null
  br i1 %.not129.not, label %fail, label %L168

L168:                                             ; preds = %L147
  %memoryref_mem55 = load atomic ptr, ptr %"tm::TMClassifier.clauses.keys_ptr73" unordered, align 8
  %memory_data_ptr47 = getelementptr inbounds { i64, ptr }, ptr %memoryref_mem55, i64 0, i32 1
  %memoryref_data49 = load ptr, ptr %memory_data_ptr47, align 8
  %13 = getelementptr i8, ptr %memoryref_data49, i64 %value_phi27
  %.not130 = icmp eq i64 %value_phi27, 9223372036854775807
  %14 = add i64 %value_phi27, 1
  %value_phi69 = select i1 %.not130, i64 0, i64 %14
  br label %L79

L171:                                             ; preds = %L143, %L131, %L79, %L52, %L40, %top
  %value_phi46 = phi i8 [ -128, %L52 ], [ -128, %top ], [ %value_phi17.value_phi14, %L131 ], [ %value_phi17.value_phi14, %L143 ], [ %value_phi17.value_phi14, %L79 ], [ -128, %L40 ]
  ret i8 %value_phi46

fail:                                             ; preds = %L147
  %jl_undefref_exception = load ptr, ptr @jl_undefref_exception, align 8
  call void @ijl_throw(ptr nonnull %jl_undefref_exception)
  unreachable

fail98:                                           ; preds = %L56
  %jl_undefref_exception97 = load ptr, ptr @jl_undefref_exception, align 8
  call void @ijl_throw(ptr nonnull %jl_undefref_exception97)
  unreachable
}
