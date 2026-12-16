// SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
// SPDX-License-Identifier: BSD-3-Clause
//
// The ImageSource Mandelbrot path only needs the vector/runtime declarations and
// stream handle from the CUDA driver headers.  MCC does not ship cuda.h, but its
// CUDA-compatible mode provides the corresponding MUSA declarations.

#pragma once

#if defined( __MUSACC__ ) || defined( __MUSA__ )
#    include <musa_runtime.h>
using CUstream = musaStream_t;
#else
#    include <cuda.h>
#endif
