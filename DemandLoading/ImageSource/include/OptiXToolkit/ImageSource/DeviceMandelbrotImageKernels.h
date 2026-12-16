// SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
// SPDX-License-Identifier: BSD-3-Clause
//
// Public entry point for the production Mandelbrot image-source kernel.

#pragma once

#include <OptiXToolkit/ImageSource/DeviceMandelbrotParams.h>

namespace imageSource {

/// Launch the production Mandelbrot image kernel on the supplied CUDA/MUSA stream.
void launchReadMandelbrotImage( const MandelbrotParams& params, CUstream stream );

}  // namespace imageSource
