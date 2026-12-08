// Host code. The GPU code itself lives in kernels.d.
//
// The kernels are built for both compute targets listed on the DCompute page of
// the D Compiler property pages (-mdcompute-targets=cuda-750,ocl-210), but the
// host side of the "dcompute" package has a different interface for every
// driver, so the driver is selected with a version identifier: define either
// "CUDA" or "OpenCL" as a Version Identifier on the General page of those
// property pages. The project starts out with CUDA.
//
// This project uses the "dcompute" package, so running it requires a computer
// with an NVIDIA (CUDA) or an OpenCL GPU. A .vcxproj has no DUB integration, so
// the sources of the packages are taken from dub's package cache (see the "DUB
// packages" section in the project file). Fetch them once before the first
// build:
//
//	dub fetch --recursive dcompute
module main;

import std.experimental.allocator : theAllocator;
import std.exception : enforce;
import std.file : read;
import std.stdio;

import ldc.dcompute;

version (CUDA)
	import dcompute.driver.cuda;
else version (OpenCL)
	import dcompute.driver.ocl;
else
	static assert(false, "Define the CUDA or the OpenCL version identifier on the "
		~ "General page of the D Compiler property pages.");

import kernels;

// LDC names the kernel file "<module>_<target>_<bits>", a .ptx for CUDA and a
// .spv for OpenCL, and writes it into the project directory. That directory is
// also the working directory set for debugging, so the plain file name works
// when started from Visual Studio.
version (CUDA)
	enum string kernelFile = "kernels_cuda750_64.ptx";
else
	enum string kernelFile = "kernels_ocl210_64.spv";

void main()
{
	enum size_t N = 128;
	enum float c = 5.0f;

	float[] a = new float[N];
	float[] b = new float[N];
	foreach (i; 0 .. N)
		a[i] = i;

	addOnGPU(a, b, c);

	writeln(b[0 .. 8]);
}

version (CUDA)
{
	void addOnGPU(float[] a, float[] b, float c)
	{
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
		uint[3] grid = [cast(uint) a.length, 1, 1], block = [32, 1, 1];
		q.enqueue!(add)(grid, block)(bufB, bufA, c);

		bufB.copy!(Copy.deviceToHost);
	}
}
else
{
	void addOnGPU(float[] a, float[] b, float c)
	{
		Platform.initialise();

		auto platforms = Platform.getPlatforms(theAllocator);
		enforce(platforms.length, "no OpenCL platform found");

		// the SPIR-V kernel file needs the OpenCL 2.1 entry points
		DerelictCL.reload(CLVersion.CL21);

		auto devices = platforms[0].getDevices(theAllocator);
		enforce(devices.length, "no OpenCL device found");

		auto ctx = Context(devices[0 .. 1], null);
		scope (exit) ctx.release();

		Program.globalProgram = ctx.createProgram(cast(void[]) read(kernelFile));
		try
			Program.globalProgram.build(devices, "");
		catch(DComputeDriverException e)
		{
			writeln(Build(Program.globalProgram, devices[0]).log);
			throw e;
		}

		auto q = ctx.createQueue(devices[0], Queue.Properties.outOfOrderExecution);
		scope (exit) q.release();

		// the buffers alias the host arrays, so the kernel writes directly into
		// a and b and there is nothing to copy back afterwards
		Buffer!float bufA = ctx.createBuffer(a, Memory.Flags.useHostPointer | Memory.Flags.readWrite);
		scope (exit) Memory(bufA.raw).release();
		Buffer!float bufB = ctx.createBuffer(b, Memory.Flags.useHostPointer | Memory.Flags.readWrite);
		scope (exit) Memory(bufB.raw).release();

		// one thread per element, the driver picks the block size
		q.enqueue!(add)([a.length])(bufB, bufA, c).wait();
	}
}
