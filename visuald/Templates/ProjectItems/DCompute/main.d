// Host code. The GPU code itself lives in kernels.d.
//
// This project uses the "dcompute" package for the CUDA driver bindings, so
// running it requires a computer with an NVIDIA GPU. A .vcxproj has no DUB
// integration, so the sources of the packages are taken from dub's package
// cache (see the "DUB packages" section in the project file). Fetch them once
// before the first build:
//
//	dub fetch --recursive dcompute
//
// To use an OpenCL device instead, import dcompute.driver.ocl and create the
// program with ctx.createProgram(cast(void[]) read(kernelFile)) for
// "kernels_ocl210_64.spv". The context, queue and buffer functions of that
// driver have a different interface than the CUDA ones used below.
module main;

import std.experimental.allocator : theAllocator;
import std.exception : enforce;
import std.stdio;

import ldc.dcompute;
import dcompute.driver.cuda;

import kernels;

// LDC names the kernel file "<module>_<target>_<bits>.ptx" and writes it into
// the project directory. That directory is also the working directory set for
// debugging, so the plain file name works when started from Visual Studio.
enum kernelFile = "kernels_cuda750_64.ptx";

void main()
{
	enum size_t N = 128;
	enum float c = 5.0f;

	float[] a = new float[N];
	float[] b = new float[N];
	foreach (i; 0 .. N)
		a[i] = i;

	Platform.initialise();

	auto devs = Platform.getDevices(theAllocator);
	enforce(devs.length, "no CUDA device found");

	auto ctx = Context(devs[0]);
	scope (exit) ctx.detach();

	Program.globalProgram = Program.fromFile(kernelFile);

	auto q = Queue(false);

	Buffer!float bufA = Buffer!float(a);
	scope (exit) bufA.release();
	Buffer!float bufB = Buffer!float(b);
	scope (exit) bufB.release();

	bufA.copy!(Copy.hostToDevice);

	// one thread per element, in blocks of 32 threads
	q.enqueue!(add)([N, 1, 1], [32, 1, 1])(bufB, bufA, c);

	bufB.copy!(Copy.deviceToHost);

	writeln(b[0 .. 8]);
}
