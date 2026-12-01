using System;
using System.Runtime.CompilerServices;

/// <summary>
/// 3D gradient noise in double precision. FastNoiseLite takes 32-bit
/// coordinates, which is not enough for meter detail on a planet.
/// Pure functions of position and key, safe to call from any thread.
/// </summary>
public static class Noise3
{
	private static readonly double[] GX = { 1, -1, 1, -1, 1, -1, 1, -1, 0, 0, 0, 0, 1, -1, 0, 0 };
	private static readonly double[] GY = { 1, 1, -1, -1, 0, 0, 0, 0, 1, -1, 1, -1, 1, 1, -1, -1 };
	private static readonly double[] GZ = { 0, 0, 0, 0, 1, 1, -1, -1, 1, 1, -1, -1, 0, 0, 1, -1 };

	/// <summary>Result is roughly in [-1, 1].</summary>
	public static double Sample(double x, double y, double z, long key)
	{
		double fx = Math.Floor(x);
		double fy = Math.Floor(y);
		double fz = Math.Floor(z);
		long ix = (long)fx;
		long iy = (long)fy;
		long iz = (long)fz;
		x -= fx;
		y -= fy;
		z -= fz;

		long x0 = ix * 73856093L ^ key;
		long x1 = (ix + 1) * 73856093L ^ key;
		long y0 = iy * 19349663L;
		long y1 = (iy + 1) * 19349663L;
		long z0 = iz * 83492791L;
		long z1 = (iz + 1) * 83492791L;

		double xm = x - 1.0;
		double ym = y - 1.0;
		double zm = z - 1.0;
		double na = Gradient(x0 ^ y0 ^ z0, x, y, z);
		double nb = Gradient(x1 ^ y0 ^ z0, xm, y, z);
		double nc = Gradient(x0 ^ y1 ^ z0, x, ym, z);
		double nd = Gradient(x1 ^ y1 ^ z0, xm, ym, z);
		double ne = Gradient(x0 ^ y0 ^ z1, x, y, zm);
		double nf = Gradient(x1 ^ y0 ^ z1, xm, y, zm);
		double ng = Gradient(x0 ^ y1 ^ z1, x, ym, zm);
		double nh = Gradient(x1 ^ y1 ^ z1, xm, ym, zm);

		double u = x * x * x * (x * (x * 6.0 - 15.0) + 10.0);
		double v = y * y * y * (y * (y * 6.0 - 15.0) + 10.0);
		double w = z * z * z * (z * (z * 6.0 - 15.0) + 10.0);

		double low = na + u * (nb - na);
		low += v * (nc + u * (nd - nc) - low);
		double high = ne + u * (nf - ne);
		high += v * (ng + u * (nh - ng) - high);
		return low + w * (high - low);
	}

	[MethodImpl(MethodImplOptions.AggressiveInlining)]
	private static double Gradient(long corner, double x, double y, double z)
	{
		// 32-bit mix; the mask keeps the product positive for the shift.
		int g = (int)(((corner & 0xffffffffL) * 0x27d4eb2dL >> 27) & 15);
		return GX[g] * x + GY[g] * y + GZ[g] * z;
	}
}
