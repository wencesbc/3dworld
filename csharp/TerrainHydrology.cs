using System;
using System.Collections.Generic;

/// <summary>
/// Rivers and lakes. A coarse drainage network is computed once over the whole
/// planet (depressions filled, rain accumulated downhill); the fine terrain is
/// then carved along it.
/// </summary>
public partial class TerrainGenerator
{
	private const int HydroSide = 256;          // cells per cube face side
	private const double RiverThreshold = 18.0; // accumulated rain, in cells
	private const double LakeMinDepth = 45.0;
	private const double Dry = -20.0;           // fresh water depth far from any

	private bool _hydroReady;
	private double _cellSize;
	private double _riverSea;                   // sea level the network drains to
	private int[] _neighbors;                   // 9 per cell, itself first
	private int[] _receiver;                    // downstream cell, -1 in the sea
	private double[] _level;                    // water level of a river or lake
	private float[] _halfWidth;                 // of the river, 0 if none
	private bool[] _lake;
	private double[] _cx, _cy, _cz;             // cell centers, meters

	public int RiverCells { get; private set; }
	public int LakeCells { get; private set; }

	/// <summary>Call after Setup, before any chunk is generated.</summary>
	public void BuildHydrology(double seaLevel)
	{
		_hydroReady = false;
		_riverSea = seaLevel;
		int count = 6 * HydroSide * HydroSide;
		_cellSize = _a * Math.PI / 2.0 / HydroSide;
		_neighbors = new int[count * 9];
		_receiver = new int[count];
		_level = new double[count];
		_halfWidth = new float[count];
		_lake = new bool[count];
		_cx = new double[count];
		_cy = new double[count];
		_cz = new double[count];
		var ground = new double[count];
		var rain = new double[count];

		System.Threading.Tasks.Parallel.For(0, count, c =>
		{
			int face = c / (HydroSide * HydroSide);
			int i = c % HydroSide;
			int j = c / HydroSide % HydroSide;
			double step = 2.0 / HydroSide;
			var (dx, dy, dz) = Unit(face, -1.0 + step * (i + 0.5), -1.0 + step * (j + 0.5));
			_cx[c] = dx * _a;
			_cy[c] = dy * _a;
			_cz[c] = dz * _a;
			ground[c] = HeightAndContinent(dx, dy, dz, _cellSize, out double continent);
			double warmth = Temperature(dx, dy, Weather(dx, dy, dz), ground[c] - seaLevel);
			rain[c] = (0.08 + RawMoisture(dx, dy, dz, continent)) * (warmth < 250.0 ? 0.15 : 1.0);
			int k = c * 9;
			_neighbors[k++] = c;
			for (int oj = -1; oj <= 1; oj++)
				for (int oi = -1; oi <= 1; oi++)
				{
					if (oi == 0 && oj == 0)
						continue;
					// Offsets past a face edge land on the neighbor face.
					var (nx, ny, nz) = Unit(face, -1.0 + step * (i + 0.5 + oi), -1.0 + step * (j + 0.5 + oj));
					_neighbors[k++] = CellOf(nx, ny, nz);
				}
		});

		// Priority flood from the sea: every cell drains towards the one that
		// reached it, and depressions fill up to their outlet.
		var visited = new bool[count];
		var order = new List<int>(count);
		var queue = new PriorityQueue<int, double>();
		for (int c = 0; c < count; c++)
		{
			if (ground[c] >= seaLevel)
				continue;
			visited[c] = true;
			_receiver[c] = -1;
			_level[c] = seaLevel;
			queue.Enqueue(c, seaLevel);
		}
		if (queue.Count == 0)
			return;
		while (queue.TryDequeue(out int c, out _))
		{
			order.Add(c);
			for (int k = 1; k < 9; k++)
			{
				int n = _neighbors[c * 9 + k];
				if (visited[n])
					continue;
				visited[n] = true;
				_receiver[n] = c;
				_level[n] = Math.Max(ground[n], _level[c] + 0.05);
				queue.Enqueue(n, _level[n]);
			}
		}

		var flow = new double[count];
		for (int index = order.Count - 1; index >= 0; index--)
		{
			int c = order[index];
			flow[c] += rain[c];
			if (_receiver[c] >= 0)
				flow[_receiver[c]] += flow[c];
		}

		RiverCells = 0;
		LakeCells = 0;
		for (int c = 0; c < count; c++)
		{
			if (_receiver[c] < 0)
				continue;
			if (flow[c] > RiverThreshold)
			{
				_halfWidth[c] = (float)Math.Clamp(7.0 * Math.Sqrt(flow[c] - RiverThreshold * 0.5), 15.0, 1200.0);
				RiverCells++;
			}
			// Dry climates leave their basins empty.
			if (_level[c] - ground[c] > LakeMinDepth && rain[c] > 0.5)
			{
				_lake[c] = true;
				LakeCells++;
			}
		}
		_hydroReady = true;
	}

	private static int CellOf(double dx, double dy, double dz)
	{
		int face = 0;
		double best = double.NegativeInfinity;
		for (int f = 0; f < 6; f++)
		{
			Godot.Vector3 n = Faces[f][0];
			double dot = dx * n.X + dy * n.Y + dz * n.Z;
			if (dot > best)
			{
				best = dot;
				face = f;
			}
		}
		Godot.Vector3 ua = Faces[face][1];
		Godot.Vector3 va = Faces[face][2];
		double u = Math.Atan((dx * ua.X + dy * ua.Y + dz * ua.Z) / best) * 4.0 / Math.PI;
		double v = Math.Atan((dx * va.X + dy * va.Y + dz * va.Z) / best) * 4.0 / Math.PI;
		int i = Math.Clamp((int)((u + 1.0) * 0.5 * HydroSide), 0, HydroSide - 1);
		int j = Math.Clamp((int)((v + 1.0) * 0.5 * HydroSide), 0, HydroSide - 1);
		return face * HydroSide * HydroSide + j * HydroSide + i;
	}

	/// <summary>
	/// Carves the river valleys and lake shores into `ground` and returns the
	/// depth of fresh water, negative where dry.
	/// </summary>
	private double FreshWater(double x, double y, double z, double spacing, ref double ground)
	{
		// Meanders: bend the lookup position at three sizes.
		double wx = x, wy = y, wz = z;
		Bend(x, y, z, _cellSize * 0.9, _cellSize * 0.32, 0, ref wx, ref wy, ref wz);
		Bend(x, y, z, 7000.0, 1500.0, 1, ref wx, ref wy, ref wz);
		Bend(x, y, z, 1100.0, 200.0, 2, ref wx, ref wy, ref wz);
		double length = Math.Sqrt(wx * wx + wy * wy + wz * wz);
		int cell = CellOf(wx / length, wy / length, wz / length);
		double scale = _a / length;
		wx *= scale;
		wy *= scale;
		wz *= scale;

		double nearest = double.PositiveInfinity;   // distance to a river bank
		double riverDistance = 0.0, riverWidth = 0.0, riverLevel = 0.0;
		double lakeWeight = 0.0, lakeLevel = 0.0;
		for (int k = 0; k < 9; k++)
		{
			int c = _neighbors[cell * 9 + k];
			if (_lake[c])
			{
				double lx = wx - _cx[c], ly = wy - _cy[c], lz = wz - _cz[c];
				double reach = Math.Sqrt(lx * lx + ly * ly + lz * lz) / _cellSize;
				double weight = 1.0 - SmoothStep(0.45, 1.05, reach);
				if (weight > lakeWeight)
				{
					lakeWeight = weight;
					lakeLevel = _level[c];
				}
			}
			if (_halfWidth[c] <= 0.0f)
				continue;
			int r = _receiver[c];
			double sx = _cx[r] - _cx[c], sy = _cy[r] - _cy[c], sz = _cz[r] - _cz[c];
			double t = ((wx - _cx[c]) * sx + (wy - _cy[c]) * sy + (wz - _cz[c]) * sz)
				/ (sx * sx + sy * sy + sz * sz);
			t = Math.Clamp(t, 0.0, 1.0);
			// The closest point of the chord, lifted back onto the sphere: the
			// chord dips tens of meters below it.
			double qx = _cx[c] + sx * t, qy = _cy[c] + sy * t, qz = _cz[c] + sz * t;
			double lift = _a / Math.Sqrt(qx * qx + qy * qy + qz * qz);
			double ex = wx - qx * lift, ey = wy - qy * lift, ez = wz - qz * lift;
			double distance = Math.Sqrt(ex * ex + ey * ey + ez * ez);
			double width = Lerp(_halfWidth[c], Math.Max(_halfWidth[r], _halfWidth[c]), t);
			if (distance - width < nearest)
			{
				nearest = distance - width;
				riverDistance = distance;
				riverWidth = width;
				riverLevel = Lerp(_level[c], _level[r], t);
			}
		}

		double fresh = Dry;
		// A river flows into whatever covers it: the sea or a lake.
		double natural = ground;
		bool inLake = natural < lakeLevel && lakeWeight > 0.3;
		if (!double.IsPositiveInfinity(nearest) && natural > _riverSea - 3.0 && !inLake)
		{
			// Towards the coast the water comes down to sea level, so the river
			// reaches it without a step or a gap.
			double level = Lerp(_riverSea, riverLevel - 1.5, SmoothStep(0.0, 80.0, natural - _riverSea));
			// The further the terrain is from the water, the wider the valley or
			// the embankment, so the slopes stay gentle.
			double valley = riverWidth * 2.5 + 180.0 + 14.0 * Math.Abs(natural - level);
			if (spacing > riverWidth * 1.5)
			{
				// Too coarse to carve: only paint the line, if wide enough to see.
				// Vertices beside the line stay barely dry, so it does not break
				// up between them.
				double reach = Math.Max(riverWidth, spacing * 0.75);
				// A ramp through the bank rather than wet or dry: between two
				// vertices the shore lands where the bank is, not halfway.
				if (riverWidth * 20.0 > spacing && riverDistance < reach * 2.0)
					fresh = Math.Clamp((reach - riverDistance) / spacing * 1.2, -0.5, 0.6);
			}
			else if (riverDistance < riverWidth)
			{
				double s = riverDistance / riverWidth;
				double depth = 1.5 + riverWidth * 0.012;
				ground = level - 0.4 - depth * (1.0 - s * s);
				fresh = level - ground;
			}
			else if (riverDistance < valley)
			{
				// Banks: low ground is raised to hold the water, high ground is
				// cut into a valley.
				double t = (riverDistance - riverWidth) / (valley - riverWidth);
				double bank = level + 0.6 + 8.0 * t;
				ground = Lerp(bank, natural, SmoothStep(0.0, 1.0, t));
				fresh = Math.Max(Math.Min(level - ground, -0.4), Dry);
				// Just past the bank, continue the 0.4 m of water at the edge of
				// the channel down to dry over a vertex spacing, so that the
				// shore is drawn where the bank is.
				double edge = 0.4 - (riverDistance - riverWidth) / Math.Max(spacing, 0.5) * 0.8;
				if (edge > -0.4)
					fresh = Math.Max(fresh, edge);
			}
		}

		bool channel = riverDistance < riverWidth && nearest < 0.0;
		// A lake shore may not dam a river that runs below the lake.
		if (lakeWeight > 0.0 && !(channel && lakeWeight <= 0.3 && lakeLevel > riverLevel))
		{
			// The shore rises where the lake ends.
			if (ground < lakeLevel + 2.0)
				ground = Lerp(lakeLevel + 2.0, ground, SmoothStep(0.15, 0.45, lakeWeight));
			double water = lakeLevel - ground;
			if (lakeWeight > 0.3 && water > fresh)
				fresh = Math.Max(water, Dry);
		}
		return fresh;
	}

	/// <summary>
	/// Unit direction of a point in the middle of a river whose half width lies
	/// in the range, or an empty array. `skip` picks a different one.
	/// </summary>
	public double[] FindRiver(double minHalfWidth, double maxHalfWidth, int skip, double along)
	{
		if (!_hydroReady)
			return Array.Empty<double>();
		for (int c = 0; c < _halfWidth.Length; c++)
		{
			int r = _receiver[c];
			if (_halfWidth[c] < minHalfWidth || _halfWidth[c] > maxHalfWidth || r < 0 || _receiver[r] < 0
				|| _lake[c] || _lake[r] || Math.Abs(_cy[c]) > _a * 0.75)
				continue;
			if (skip-- > 0)
				continue;
			var (x, y, z) = RiverPoint(c, along);
			return new[] { x, y, z, (double)_halfWidth[c] };
		}
		return Array.Empty<double>();
	}

	/// <summary>
	/// Unit direction of the river that leaves cell `c`, a fraction `along` of
	/// the way to the next one. Undoes the meanders: finds the point that bends
	/// onto the straight segment.
	/// </summary>
	private (double, double, double) RiverPoint(int c, double along)
	{
		int r = _receiver[c];
		double mx = Lerp(_cx[c], _cx[r], along), my = Lerp(_cy[c], _cy[r], along), mz = Lerp(_cz[c], _cz[r], along);
		double onSphere = _a / Math.Sqrt(mx * mx + my * my + mz * mz);
		mx *= onSphere;
		my *= onSphere;
		mz *= onSphere;
		double x = mx, y = my, z = mz;
		for (int step = 0; step < 30; step++)
		{
			double wx = x, wy = y, wz = z;
			Bend(x, y, z, _cellSize * 0.9, _cellSize * 0.32, 0, ref wx, ref wy, ref wz);
			Bend(x, y, z, 7000.0, 1500.0, 1, ref wx, ref wy, ref wz);
			Bend(x, y, z, 1100.0, 200.0, 2, ref wx, ref wy, ref wz);
			double length = Math.Sqrt(wx * wx + wy * wy + wz * wz) / _a;
			x += (mx - wx / length) * 0.5;
			y += (my - wy / length) * 0.5;
			z += (mz - wz / length) * 0.5;
		}
		double norm = Math.Sqrt(x * x + y * y + z * z);
		return (x / norm, y / norm, z / norm);
	}

	/// <summary>
	/// Equirectangular map of the rivers, for views too far away to show their
	/// geometry: brighter for wider ones. Longitude -180 at the left.
	/// </summary>
	public Godot.Image RiverMap(int width, int height)
	{
		var map = new byte[width * height];
		if (_hydroReady)
		{
			const int Steps = 40;
			var points = new (double X, double Y, byte Value)[_halfWidth.Length * Steps];
			System.Threading.Tasks.Parallel.For(0, _halfWidth.Length, c =>
			{
				if (_halfWidth[c] <= 0.0f || _receiver[c] < 0)
					return;
				byte value = (byte)(255.0 * Math.Clamp(0.45 + _halfWidth[c] / 500.0, 0.0, 1.0));
				for (int step = 0; step < Steps; step++)
				{
					var (dx, dy, dz) = RiverPoint(c, (step + 0.5) / Steps);
					if (HeightAndContinent(dx, dy, dz, 3000.0, out _) < _riverSea)
						continue;
					// Latitude and longitude of the ellipsoid normal.
					double nx = dx / _a, ny = dy / _b, nz = dz / _a;
					double lat = Math.Asin(ny / Math.Sqrt(nx * nx + ny * ny + nz * nz));
					double lon = Math.Atan2(-nz, nx);
					points[c * Steps + step] = ((lon + Math.PI) / Math.Tau * width - 0.5,
						(Math.PI / 2.0 - lat) / Math.PI * height - 0.5, value);
				}
			});
			foreach (var (px, py, value) in points)
			{
				if (value == 0)
					continue;
				int i = (int)Math.Floor(px), j = (int)Math.Floor(py);
				double fx = px - i, fy = py - j;
				for (int corner = 0; corner < 4; corner++)
				{
					int x = ((i + (corner & 1)) % width + width) % width;
					int y = Math.Clamp(j + (corner >> 1), 0, height - 1);
					double weight = ((corner & 1) == 0 ? 1.0 - fx : fx) * ((corner >> 1) == 0 ? 1.0 - fy : fy);
					byte v = (byte)(value * Math.Min(weight * 1.8, 1.0));
					map[y * width + x] = Math.Max(map[y * width + x], v);
				}
			}
		}
		var image = Godot.Image.CreateFromData(width, height, false, Godot.Image.Format.L8, map);
		image.GenerateMipmaps();
		return image;
	}

	private void Bend(double x, double y, double z, double wavelength, double amplitude, int index,
		ref double wx, ref double wy, ref double wz)
	{
		double f = 1.0 / wavelength;
		long key = _keys[10] + 4001L * (index + 1);
		wx += amplitude * Noise3.Sample(x * f, y * f, z * f, key);
		wy += amplitude * Noise3.Sample(x * f, y * f, z * f, key + 1);
		wz += amplitude * Noise3.Sample(x * f, y * f, z * f, key + 2);
	}
}
