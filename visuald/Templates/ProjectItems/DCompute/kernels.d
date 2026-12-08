// Device code. LDC compiles this module for the compute targets listed on the
// DCompute page of the project's D Compiler property page
// (-mdcompute-targets=cuda-750,ocl-210), writing one kernel file per target
// ("kernels_cuda750_64.ptx" and "kernels_ocl210_64.spv") into the directory
// of the project file. main.d uses one of the two, depending on whether the
// CUDA or the OpenCL version identifier is defined.
@compute(CompileFor.deviceOnly)
module kernels;

import ldc.dcompute;
import dcompute.std.index;

alias gf = GlobalPointer!float;

/// Adds c to every element of a and stores the result in b.
@kernel() void add(gf b, gf a, float c)
{
	auto i = GlobalIndex.x;
	b[i] = a[i] + c;
}
