using System;
using Godot;

/// <summary>
/// Height field of the planet and mesh data of its chunks. Read-only after
/// Setup, so worker threads can share one instance.
/// Used from GDScript through terrain.gd.
/// </summary>
public partial class TerrainGenerator : RefCounted
{
	private const double Finest = 4.0;          // shortest noise wavelength, meters
	private const int ThresholdSamples = 4000;

	/// <summary>Per cube face: normal, u axis, v axis. Same table as planet_chunk.gd.</summary>
	private static readonly Vector3[][] Faces =
	{
		new[] { new Vector3(1, 0, 0), new Vector3(0, 0, -1), new Vector3(0, 1, 0) },
		new[] { new Vector3(-1, 0, 0), new Vector3(0, 0, 1), new Vector3(0, 1, 0) },
		new[] { new Vector3(0, 1, 0), new Vector3(1, 0, 0), new Vector3(0, 0, -1) },
		new[] { new Vector3(0, -1, 0), new Vector3(1, 0, 0), new Vector3(0, 0, 1) },
		new[] { new Vector3(0, 0, 1), new Vector3(1, 0, 0), new Vector3(0, 1, 0) },
		new[] { new Vector3(0, 0, -1), new Vector3(-1, 0, 0), new Vector3(0, 1, 0) },
	};

	private double _a;                          // equatorial radius
	private double _b;                          // polar radius
	private readonly long[] _keys = new long[24];     // 11..14 also place plants
	private double _coast;                      // continent noise value at height 0

	private double _continentSize, _continentWarp, _interiorHeight, _shelfDepth, _oceanDepth;
	private double _beltSize, _beltWidth, _mountainHeight, _mountainSize, _trenchDepth;
	private double _hillHeight, _hillSize, _roughness, _valleyDepth, _valleySize;
	private double _volcanoHeight, _volcanoDensity, _canyonDepth;
	private double _craterDensity, _craterSmallest, _craterDepthScale;
	private double _giantVolcano, _basinDepth;
	private Vector3 _giantDirection, _basinDirection;

	/// <param name="parameters">A PlanetParams object.</param>
	public void Setup(GodotObject parameters)
	{
		double Read(string name) => parameters.Get(name).AsDouble();

		_a = Read("radius");
		_b = _a * (1.0 - Read("flattening"));
		_continentSize = Read("continent_size");
		_continentWarp = Read("continent_warp");
		_interiorHeight = Read("interior_height");
		_shelfDepth = Read("shelf_depth");
		_oceanDepth = Read("ocean_depth");
		_beltSize = Read("belt_size");
		_beltWidth = Read("belt_width");
		_mountainHeight = Read("mountain_height");
		_mountainSize = Read("mountain_size");
		_trenchDepth = Read("trench_depth");
		_hillHeight = Read("hill_height");
		_hillSize = Read("hill_size");
		_roughness = Read("roughness");
		_valleyDepth = Read("valley_depth");
		_valleySize = Read("valley_size");
		_volcanoHeight = Read("volcano_height");
		_volcanoDensity = Read("volcano_density");
		_canyonDepth = Read("canyon_depth");
		_craterDensity = Read("crater_density");
		_craterSmallest = Read("crater_smallest");
		_craterDepthScale = Read("crater_depth_scale");
		_giantVolcano = Read("giant_volcano");
		_basinDepth = Read("basin_depth");

		var rng = new RandomNumberGenerator();
		rng.Seed = (ulong)(parameters.Get("seed_value").AsInt64() ^ 0x5eed);
		for (int i = 0; i < _keys.Length; i++)
			_keys[i] = rng.Randi();

		SetupClimate(parameters);
		_giantDirection = RandomDirection(rng, 0.6f);
		_basinDirection = RandomDirection(rng, 1.0f);

		// Pick the coast value that leaves the requested fraction of land.
		var values = new double[ThresholdSamples];
		double golden = Math.PI * (3.0 - Math.Sqrt(5.0));
		for (int i = 0; i < ThresholdSamples; i++)
		{
			double y = 1.0 - 2.0 * (i + 0.5) / ThresholdSamples;
			double r = Math.Sqrt(1.0 - y * y);
			values[i] = Continent(_a * r * Math.Cos(golden * i), _a * y, _a * r * Math.Sin(golden * i), 0.0);
		}
		Array.Sort(values);
		_coast = values[(int)((1.0 - Read("land_fraction")) * (ThresholdSamples - 1))];
	}

	/// <summary>
	/// Height above the ellipsoid in the unit direction (dx, dy, dz). `spacing`
	/// is the sample distance; detail too small to be sampled is faded out.
	/// </summary>
	public double Height(double dx, double dy, double dz, double spacing) =>
		Ground(dx, dy, dz, spacing, out _, out _);

	/// <summary>Height of the ground or of the river or lake over it.</summary>
	public double SurfaceHeight(double dx, double dy, double dz, double spacing)
	{
		double ground = Ground(dx, dy, dz, spacing, out _, out double fresh);
		return ground + Math.Max(fresh, 0.0);
	}

	/// <summary>Terrain with the river valleys carved, and the fresh water on it.</summary>
	private double Ground(double dx, double dy, double dz, double spacing, out double continent, out double fresh)
	{
		double ground = HeightAndContinent(dx, dy, dz, spacing, out continent);
		fresh = _hydroReady ? FreshWater(dx * _a, dy * _a, dz * _a, spacing, ref ground) : Dry;
		return ground;
	}

	/// <summary>Height, and how far inland the continent noise places the point.</summary>
	private double HeightAndContinent(double dx, double dy, double dz, double spacing, out double continent)
	{
		double x = dx * _a;
		double y = dy * _a;
		double z = dz * _a;

		double c = Continent(x, y, z, spacing) - _coast;
		continent = c;
		double baseHeight;
		if (c >= 0.0)
			baseHeight = _interiorHeight * SmoothStep(0.0, 0.45, c);
		else if (c > -0.06)
			baseHeight = _shelfDepth * c / 0.06;
		else
			baseHeight = -Lerp(_shelfDepth, _oceanDepth, SmoothStep(0.06, 0.22, -c));
		double land = SmoothStep(-0.12, 0.08, c);

		// Mountain belts follow the zero crossings of a very large noise.
		double f = 1.0 / _beltSize;
		double crossing = Noise3.Sample(x * f, y * f, z * f, _keys[4])
			+ 0.35 * Noise3.Sample(x * f * 2.7, y * f * 2.7, z * f * 2.7, _keys[5]);
		double belt = 1.0 - SmoothStep(0.0, _beltWidth, Math.Abs(crossing));
		double region = Noise3.Sample(x * f * 0.8, y * f * 0.8, z * f * 0.8, _keys[6]);
		double uplift = belt * SmoothStep(-0.2, 0.3, region);

		double mountains = 0.0;
		if (uplift > 0.001)
			mountains = _mountainHeight * uplift * Lerp(0.35, 1.0, land) * Ridged(x, y, z, spacing);

		// Trenches take the belts without mountains, away from the continents.
		double trench = _trenchDepth * belt * belt
			* SmoothStep(0.0, 0.35, -region) * (1.0 - land);

		// Plains and rough country.
		double g = 1.0 / (_hillSize * 14.0);
		double rugged = SmoothStep(-0.35, 0.45, Noise3.Sample(x * g, y * g, z * g, _keys[7]));
		rugged = Math.Clamp(0.06 + 0.7 * rugged * rugged + uplift, 0.0, 1.0) * Lerp(0.35, 1.0, land);

		double hills = _hillHeight * rugged * Hills(x, y, z, spacing);
		double valleys = _valleyDepth * land * (0.25 + rugged) * 0.8 * Valleys(x, y, z, spacing);

		double total = baseHeight + mountains - trench + hills - valleys;
		if (_volcanoHeight > 0.0)
			total += Volcanoes(x, y, z, spacing);
		if (_canyonDepth > 0.0)
			total -= _canyonDepth * Canyons(x, y, z, spacing);
		if (_craterDensity > 0.001)
			total += Craters(x, y, z, spacing);
		if (_giantVolcano > 0.0)
		{
			double t = AngleTo(_giantDirection, dx, dy, dz) / 0.13;
			if (t < 1.0)
			{
				// A shield with a caldera, over whatever was there.
				double cone = Math.Pow(1.0 - t, 1.5);
				double caldera = 0.16 * (1.0 - SmoothStep(0.04, 0.08, t));
				// The summit reaches its height whatever the ground below.
				total = Lerp(total, _giantVolcano, cone) - _giantVolcano * caldera;
			}
		}
		if (_basinDepth > 0.0)
		{
			// Irregular outline.
			double angle = AngleTo(_basinDirection, dx, dy, dz)
				* (1.0 + 0.18 * Noise3.Sample(dx * 6.0, dy * 6.0, dz * 6.0, _keys[9] + 5));
			double t = angle / 0.42;
			if (t < 1.5)
			{
				double floor = 1.0 - SmoothStep(0.35, 1.0, t);
				double ring = Math.Exp(-Math.Pow((t - 1.08) / 0.18, 2.0));
				total += _basinDepth * (0.14 * ring - floor);
			}
		}
		return total;
	}

	/// <summary>Heights at `count` points spread evenly over the planet, sorted.</summary>
	public float[] SortedHeights(int count, double spacing)
	{
		var heights = new float[count];
		double golden = Math.PI * (3.0 - Math.Sqrt(5.0));
		for (int i = 0; i < count; i++)
		{
			double y = 1.0 - 2.0 * (i + 0.5) / count;
			double r = Math.Sqrt(1.0 - y * y);
			heights[i] = (float)Height(r * Math.Cos(golden * i), y, r * Math.Sin(golden * i), spacing);
		}
		Array.Sort(heights);
		return heights;
	}

	/// <summary>
	/// Equirectangular map of height, moisture and weather: north at the top, longitude -180 at the left.
	/// </summary>
	public Image HeightMap(int width, int height)
	{
		var data = new float[width * height * 3];
		double spacing = Math.Tau * _a / width;
		System.Threading.Tasks.Parallel.For(0, height, j =>
		{
			double lat = Math.PI / 2.0 - (j + 0.5) / height * Math.PI;
			for (int i = 0; i < width; i++)
			{
				double lon = (i + 0.5) / width * Math.Tau - Math.PI;
				double dx = Math.Cos(lat) * Math.Cos(lon), dy = Math.Sin(lat), dz = -Math.Cos(lat) * Math.Sin(lon);
				int k = (j * width + i) * 3;
				data[k] = (float)HeightAndContinent(dx, dy, dz, spacing, out double continent);
				data[k + 1] = (float)Moisture(dx, dy, dz, continent);
				data[k + 2] = (float)Weather(dx, dy, dz);
			}
		});
		var bytes = new byte[data.Length * sizeof(float)];
		Buffer.BlockCopy(data, 0, bytes, 0, bytes.Length);
		var image = Image.CreateFromData(width, height, false, Image.Format.Rgbf, bytes);
		image.Convert(Image.Format.Rgbh);
		return image;
	}

	/// <summary>
	/// Square map of the surface (ground, river, lake or sea) around a point, on
	/// its tangent plane: used to cast the shadows of the relief. Row j, column i
	/// is at center + east * x + north * y, with x and y from -extent/2 to
	/// extent/2. Heights are above the ellipsoid; drops with curvature are left
	/// to the shader.
	/// </summary>
	/// <param name="center">Point on the ellipsoid, absolute, meters.</param>
	public Image ReliefMap(double cx, double cy, double cz, Vector3 east, Vector3 north,
		double extent, int cells, double waterLevel)
	{
		var data = new float[cells * cells];
		double cell = extent / cells;
		System.Threading.Tasks.Parallel.For(0, cells, j =>
		{
			double y = ((j + 0.5) / cells - 0.5) * extent;
			for (int i = 0; i < cells; i++)
			{
				double x = ((i + 0.5) / cells - 0.5) * extent;
				double px = (cx + east.X * x + north.X * y) / _a;
				double py = (cy + east.Y * x + north.Y * y) / _b;
				double pz = (cz + east.Z * x + north.Z * y) / _a;
				double length = Math.Sqrt(px * px + py * py + pz * pz);
				double h = SurfaceHeight(px / length, py / length, pz / length, cell);
				data[j * cells + i] = (float)Math.Max(h, waterLevel);
			}
		});
		var bytes = new byte[data.Length * sizeof(float)];
		Buffer.BlockCopy(data, 0, bytes, 0, bytes.Length);
		return Image.CreateFromData(cells, cells, false, Image.Format.Rf, bytes);
	}

	/// <summary>Mesh arrays of a quadtree chunk, with vertices relative to its center.</summary>
	/// <param name="size">Approximate edge length in meters.</param>
	/// <param name="direction">Unit-sphere direction of the chunk center.</param>
	public Godot.Collections.Dictionary GenerateChunk(
		int face, double u0, double v0, double span, int quads, double size, Vector3 direction)
	{
		int side = quads + 1;
		int wide = side + 2;                    // one extra ring for the normals
		double spacing = size / quads;

		var (mx, my, mz) = Unit(face, u0 + span * 0.5, v0 + span * 0.5);
		double centerHeight = Height(mx, my, mz, spacing);
		var (ox, oy, oz) = Surface(mx, my, mz, centerHeight);

		// Positions relative to the origin, plus the ellipsoid normal and height.
		var points = new Vector3[wide * wide];
		var ups = new Vector3[wide * wide];
		var heights = new float[wide * wide];
		var climate = new Vector2[wide * wide];
		var waters = new float[wide * wide];
		for (int j = 0; j < wide; j++)
		{
			for (int i = 0; i < wide; i++)
			{
				var (dx, dy, dz) = Unit(face, u0 + span * (i - 1) / quads, v0 + span * (j - 1) / quads);
				double h = Ground(dx, dy, dz, spacing, out double continent, out double fresh);
				var (px, py, pz) = Surface(dx, dy, dz, h);
				int k = j * wide + i;
				points[k] = new Vector3((float)(px - ox), (float)(py - oy), (float)(pz - oz));
				ups[k] = new Vector3((float)(dx / _a), (float)(dy / _b), (float)(dz / _a)).Normalized();
				heights[k] = (float)h;
				waters[k] = (float)fresh;
				climate[k] = new Vector2((float)Moisture(dx, dy, dz, continent), (float)Weather(dx, dy, dz));
			}
		}

		// The parent grid: every other vertex, sampled as coarsely as the parent
		// does, with one extra ring for its normals. Parent vertex (p, q) is
		// fine vertex (2p, 2q).
		int half = quads / 2;
		int coarseWide = half + 3;
		var coarse = new Vector3[coarseWide * coarseWide];
		var coarseUps = new Vector3[coarseWide * coarseWide];
		var coarseHeights = new float[coarseWide * coarseWide];
		var coarseWaters = new float[coarseWide * coarseWide];
		for (int q = 0; q < coarseWide; q++)
		{
			for (int p = 0; p < coarseWide; p++)
			{
				var (dx, dy, dz) = Unit(face, u0 + span * (p - 1) * 2 / quads, v0 + span * (q - 1) * 2 / quads);
				double h = Ground(dx, dy, dz, spacing * 2.0, out _, out double fresh);
				var (px, py, pz) = Surface(dx, dy, dz, h);
				int k = q * coarseWide + p;
				coarseWaters[k] = (float)fresh;
				coarse[k] = new Vector3((float)(px - ox), (float)(py - oy), (float)(pz - oz));
				coarseHeights[k] = (float)h;
			}
		}
		var coarseNormals = new Vector3[coarseWide * coarseWide];
		for (int q = 1; q <= half + 1; q++)
		{
			for (int p = 1; p <= half + 1; p++)
			{
				int k = q * coarseWide + p;
				coarseNormals[k] = (coarse[k + 1] - coarse[k - 1])
					.Cross(coarse[k + coarseWide] - coarse[k - coarseWide]).Normalized();
			}
		}

		// Surface grid followed by one skirt strip per edge.
		int count = side * side + 4 * side;
		var vertices = new Vector3[count];
		var normals = new Vector3[count];
		var geo = new Vector2[count];           // (lon, lat) in degrees
		var local = new Vector2[count];         // 0..1 across the chunk
		var elevation = new float[count];
		var surface = new float[count * 4];     // elevation, moisture, weather, fresh water
		var morph = new float[count * 4];       // offset to the parent shape, parent elevation
		var morphNormals = new float[count * 4]; // parent normal, parent fresh water
		var tops = new float[side * side];      // ground or fresh water surface
		var indices = new int[(quads * quads + 4 * quads) * 6];
		double centerLon = RadToDeg(Math.Atan2(-direction.Z, direction.X));
		double bound = 0.0;
		double top = double.NegativeInfinity;
		double low = double.PositiveInfinity;

		for (int j = 0; j < side; j++)
		{
			for (int i = 0; i < side; i++)
			{
				int k = (j + 1) * wide + i + 1;
				int index = j * side + i;
				vertices[index] = points[k];
				normals[index] = (points[k + 1] - points[k - 1]).Cross(points[k + wide] - points[k - wide]).Normalized();
				Vector3 n = ups[k];
				double lon = RadToDeg(Math.Atan2(-n.Z, n.X));
				// Keep longitude continuous inside the chunk across +-180.
				lon = centerLon + Wrap(lon - centerLon, -180.0, 180.0);
				geo[index] = new Vector2((float)lon, (float)RadToDeg(Math.Asin(Math.Clamp(n.Y, -1.0f, 1.0f))));
				local[index] = new Vector2((float)i / quads, (float)j / quads);
				elevation[index] = heights[k];
				surface[index * 4 + 1] = climate[k].X;
				surface[index * 4 + 2] = climate[k].Y;
				surface[index * 4 + 3] = waters[k];
				// Where this vertex lies on the parent mesh: on a parent vertex,
				// or halfway along a parent edge or diagonal.
				int pa = (i / 2 + 1) + (j / 2 + 1) * coarseWide;
				int pb = pa;
				if (i % 2 == 1 && j % 2 == 0)
					pb = pa + 1;
				else if (i % 2 == 0 && j % 2 == 1)
					pb = pa + coarseWide;
				else if (i % 2 == 1 && j % 2 == 1)
				{
					pb = pa + coarseWide;
					pa += 1;
				}
				Vector3 offset = (coarse[pa] + coarse[pb]) * 0.5f - points[k];
				Vector3 parentNormal = (coarseNormals[pa] + coarseNormals[pb]).Normalized();
				morph[index * 4] = offset.X;
				morph[index * 4 + 1] = offset.Y;
				morph[index * 4 + 2] = offset.Z;
				morph[index * 4 + 3] = (coarseHeights[pa] + coarseHeights[pb]) * 0.5f;
				morphNormals[index * 4] = parentNormal.X;
				morphNormals[index * 4 + 1] = parentNormal.Y;
				morphNormals[index * 4 + 2] = parentNormal.Z;
				morphNormals[index * 4 + 3] = (coarseWaters[pa] + coarseWaters[pb]) * 0.5f;
				tops[index] = heights[k] + Math.Max(waters[k], 0.0f);
				bound = Math.Max(bound, points[k].Length());
				top = Math.Max(top, heights[k]);
				low = Math.Min(low, heights[k]);
			}
		}

		int next = 0;
		void Triangles(int p0, int p1, int p2, int p3, int p4, int p5)
		{
			indices[next++] = p0;
			indices[next++] = p1;
			indices[next++] = p2;
			indices[next++] = p3;
			indices[next++] = p4;
			indices[next++] = p5;
		}

		for (int j = 0; j < quads; j++)
		{
			for (int i = 0; i < quads; i++)
			{
				int p0 = j * side + i;
				int p2 = p0 + side;
				Triangles(p0, p2, p0 + 1, p0 + 1, p2, p2 + 1);
			}
		}

		// Skirts hide the cracks between neighbors of different levels.
		float depth = (float)(spacing * 2.0 + 2.0);
		// First vertex and stride of the bottom, top, left and right edges.
		(int Start, int Stride)[] edges = { (0, 1), (side * quads, 1), (0, side), (quads, side) };
		int vertex = side * side;
		foreach (var (start, stride) in edges)
		{
			int first = vertex;
			for (int e = 0; e < side; e++)
			{
				int index = start + e * stride;
				int i = index % side;
				int j = index / side;
				vertices[vertex] = vertices[index] - ups[(j + 1) * wide + i + 1] * depth;
				normals[vertex] = normals[index];
				geo[vertex] = geo[index];
				local[vertex] = local[index];
				elevation[vertex] = elevation[index];
				Array.Copy(surface, index * 4, surface, vertex * 4, 4);
				Array.Copy(morph, index * 4, morph, vertex * 4, 4);
				Array.Copy(morphNormals, index * 4, morphNormals, vertex * 4, 4);
				vertex++;
			}
			for (int e = 0; e < quads; e++)
			{
				int p0 = start + e * stride;
				int p1 = p0 + stride;
				int s = first + e;
				Triangles(p0, s, p1, p1, s, s + 1);
			}
		}

		for (int i = 0; i < count; i++)
			surface[i * 4] = elevation[i];

		var arrays = new Godot.Collections.Array();
		arrays.Resize((int)Mesh.ArrayType.Max);
		arrays[(int)Mesh.ArrayType.Vertex] = vertices;
		arrays[(int)Mesh.ArrayType.Normal] = normals;
		arrays[(int)Mesh.ArrayType.TexUV] = geo;
		arrays[(int)Mesh.ArrayType.TexUV2] = local;
		arrays[(int)Mesh.ArrayType.Custom0] = surface;
		arrays[(int)Mesh.ArrayType.Custom1] = morph;
		arrays[(int)Mesh.ArrayType.Custom2] = morphNormals;
		arrays[(int)Mesh.ArrayType.Index] = indices;

		return new Godot.Collections.Dictionary
		{
			{ "arrays", arrays },
			{ "center", new[] { ox, oy, oz } },
			{ "radius", bound },
			{ "max_height", top },
			{ "min_height", low },
			{ "center_height", centerHeight },
			{ "heights", elevation.AsSpan(0, side * side).ToArray() },
			{ "tops", tops },
		};
	}

	/// <summary>Domain-warped fractal noise that decides where the continents are.</summary>
	private double Continent(double x, double y, double z, double spacing)
	{
		double f = 1.0 / _continentSize;
		double w = f * 1.7;
		double strength = _continentSize * 0.22 * _continentWarp;
		double wx = x + strength * Noise3.Sample(x * w, y * w, z * w, _keys[0]);
		double wy = y + strength * Noise3.Sample(x * w, y * w, z * w, _keys[1]);
		double wz = z + strength * Noise3.Sample(x * w, y * w, z * w, _keys[2]);

		double sum = 0.0;
		double amplitude = 1.0;
		double wavelength = _continentSize;
		for (int octave = 0; octave < 9; octave++)
		{
			double weight = Fade(wavelength, spacing);
			if (weight <= 0.0)
				break;
			sum += amplitude * weight * Noise3.Sample(wx * f, wy * f, wz * f, _keys[3] + octave * 1013);
			amplitude *= 0.55;
			wavelength *= 0.5;
			f *= 2.0;
		}
		return sum;
	}

	/// <summary>Ridged multifractal in 0..~1: sharp crests, smoother valley floors.</summary>
	private double Ridged(double x, double y, double z, double spacing)
	{
		double wavelength = _mountainSize;
		double amplitude = 0.5;
		double weight = 1.0;
		double sum = 0.0;
		for (int octave = 0; wavelength >= 60.0; octave++)
		{
			double fade = Fade(wavelength, spacing);
			if (fade <= 0.0)
			{
				// Mean value of the missing octaves, so distant peaks keep height.
				sum += amplitude * weight * 0.45;
				break;
			}
			double f = 1.0 / wavelength;
			double n = 1.0 - Math.Abs(Noise3.Sample(x * f, y * f, z * f, _keys[8] + octave * 1013));
			n *= n;
			sum += amplitude * weight * Lerp(0.45, n, fade);
			weight = Math.Clamp(n * 1.6, 0.0, 1.0);
			amplitude *= _roughness;
			wavelength *= 0.48;
		}
		return sum;
	}

	/// <summary>Fractal detail from hills down to rocks.</summary>
	private double Hills(double x, double y, double z, double spacing)
	{
		double wavelength = _hillSize;
		double amplitude = 1.0;
		double sum = 0.0;
		for (int octave = 0; wavelength >= Finest; octave++)
		{
			double weight = Fade(wavelength, spacing);
			if (weight <= 0.0)
				break;
			double f = 1.0 / wavelength;
			sum += amplitude * weight * Noise3.Sample(x * f, y * f, z * f, _keys[9] + octave * 1013);
			amplitude *= _roughness;
			wavelength *= 0.49;
		}
		return sum;
	}

	/// <summary>1 on a valley floor, 0 away from it. Two sizes: trunks and tributaries.</summary>
	private double Valleys(double x, double y, double z, double spacing)
	{
		double sum = 0.0;
		double wavelength = _valleySize;
		double amplitude = 0.75;
		// Bend the valleys so they meander.
		double m = 3.0 / _valleySize;
		double bend = _valleySize * 0.12;
		if (Fade(wavelength, spacing) <= 0.0)
			return 0.0;
		double bx = x + bend * Noise3.Sample(x * m, y * m, z * m, _keys[10]);
		double by = y + bend * Noise3.Sample(x * m, y * m, z * m, _keys[11]);
		double bz = z + bend * Noise3.Sample(x * m, y * m, z * m, _keys[12]);
		for (int level = 0; level < 2; level++)
		{
			double weight = Fade(wavelength * 0.25, spacing);
			if (weight <= 0.0)
				break;
			double f = 1.0 / wavelength;
			double n = Math.Abs(Noise3.Sample(bx * f, by * f, bz * f, _keys[13 + level]));
			double cut = 1.0 - SmoothStep(0.0, 0.3, n);
			sum += amplitude * weight * cut * cut;
			amplitude *= 0.35;
			wavelength *= 0.27;
		}
		return sum;
	}

	private static Vector3 RandomDirection(RandomNumberGenerator rng, float maxY)
	{
		float y = rng.RandfRange(-maxY, maxY);
		float angle = rng.RandfRange(0.0f, Mathf.Tau);
		float r = Mathf.Sqrt(1.0f - y * y);
		return new Vector3(r * Mathf.Cos(angle), y, r * Mathf.Sin(angle));
	}

	private static double AngleTo(Vector3 center, double dx, double dy, double dz) =>
		Math.Acos(Math.Clamp(center.X * dx + center.Y * dy + center.Z * dz, -1.0, 1.0));

	/// <summary>Broad shield volcanoes with a summit caldera.</summary>
	private double Volcanoes(double x, double y, double z, double spacing)
	{
		double total = 0.0;
		double cell = _a * 0.4;
		// A few giants and more numerous smaller cones.
		for (int level = 0; level < 3; level++)
		{
			if (Fade(cell * 0.12, spacing) <= 0.0)
				break;
			long bx = (long)Math.Floor(x / cell - 0.5);
			long by = (long)Math.Floor(y / cell - 0.5);
			long bz = (long)Math.Floor(z / cell - 0.5);
			for (int corner = 0; corner < 8; corner++)
			{
				long ix = bx + (corner & 1), iy = by + ((corner >> 1) & 1), iz = bz + (corner >> 2);
				ulong h = Hash(ix, iy, iz, _keys[16] + level * 7919);
				if (Unit01(h, 0) > _volcanoDensity)
					continue;
				double radius = cell * (0.12 + 0.15 * Unit01(h, 1));
				double dx = x - (ix + Unit01(h, 2)) * cell;
				double dy = y - (iy + Unit01(h, 3)) * cell;
				double dz = z - (iz + Unit01(h, 4)) * cell;
				double t = Math.Sqrt(dx * dx + dy * dy + dz * dz) / radius;
				if (t >= 1.0)
					continue;
				double height = _volcanoHeight * Math.Pow(0.3, level) * (0.5 + 0.5 * Unit01(h, 5));
				double cone = Math.Pow(1.0 - t, 1.6);
				// Caldera: the summit collapses into a flat pit.
				double caldera = 0.22 * (1.0 - SmoothStep(0.05, 0.09, t));
				total += height * (cone - caldera);
			}
			cell *= 0.35;
		}
		return total;
	}

	/// <summary>0..1, deep and narrow rifts that cross part of the planet.</summary>
	private double Canyons(double x, double y, double z, double spacing)
	{
		double f = 1.4 / _a;
		double region = Noise3.Sample(x * f, y * f, z * f, _keys[17]);
		double mask = SmoothStep(0.1, 0.4, region);
		if (mask <= 0.0)
			return 0.0;
		double line = 0.0;
		double wavelength = _a * 0.45;
		double amplitude = 1.0;
		for (int octave = 0; octave < 9; octave++)
		{
			double weight = Fade(wavelength, spacing);
			if (weight <= 0.0)
				break;
			double g = 1.0 / wavelength;
			line += amplitude * weight * Noise3.Sample(x * g, y * g, z * g, _keys[18] + octave * 1013);
			amplitude *= 0.45;
			wavelength *= 0.42;
		}
		double wall = 1.0 - SmoothStep(0.012, 0.055, Math.Abs(line));
		// Stepped walls.
		return mask * (0.65 * wall + 0.35 * wall * wall * wall);
	}

	/// <summary>Impact craters of every size, from basins down to small bowls.</summary>
	private double Craters(double x, double y, double z, double spacing)
	{
		double total = 0.0;
		double cell = _a * 0.7;
		for (int level = 0; level < 14; level++)
		{
			// A crater diameter is about a third of its cell.
			if (cell * 0.35 < _craterSmallest)
				break;
			double fade = Fade(cell * 0.12, spacing);
			if (fade <= 0.0)
				break;
			long bx = (long)Math.Floor(x / cell - 0.5);
			long by = (long)Math.Floor(y / cell - 0.5);
			long bz = (long)Math.Floor(z / cell - 0.5);
			for (int corner = 0; corner < 8; corner++)
			{
				long ix = bx + (corner & 1), iy = by + ((corner >> 1) & 1), iz = bz + (corner >> 2);
				ulong h = Hash(ix, iy, iz, _keys[19] + level * 7919);
				if (Unit01(h, 0) > _craterDensity * (level == 0 ? 0.35 : 0.8))
					continue;
				double size = Unit01(h, 1);
				double radius = cell * (0.07 + 0.2 * size * size);
				double dx = x - (ix + Unit01(h, 2)) * cell;
				double dy = y - (iy + Unit01(h, 3)) * cell;
				double dz = z - (iz + Unit01(h, 4)) * cell;
				double t = Math.Sqrt(dx * dx + dy * dy + dz * dz) / radius;
				if (t >= 1.8)
					continue;
				// Small craters are deep bowls, large ones shallow with flat floors.
				double depth = Math.Min(0.35 * radius, 1100.0 * Math.Pow(radius / 10000.0, 0.3))
					* _craterDepthScale * (0.35 + 0.65 * Unit01(h, 5));
				double rim = depth * 0.25;
				double shape;
				if (t < 1.0)
					shape = Math.Max(-depth + (depth + rim) * t * t, -depth * 0.75);
				else
				{
					double outside = 1.0 - SmoothStep(1.0, 1.8, t);
					shape = rim * outside * outside;
				}
				total += shape * fade;
			}
			cell *= 0.45;
		}
		return total;
	}

	private static ulong Hash(long x, long y, long z, long key)
	{
		unchecked
		{
			ulong h = (ulong)(x * 73856093L ^ y * 19349663L ^ z * 83492791L ^ key);
			h = (h ^ (h >> 30)) * 0xbf58476d1ce4e5b9UL;
			h = (h ^ (h >> 27)) * 0x94d049bb133111ebUL;
			return h ^ (h >> 31);
		}
	}

	/// <summary>Independent value in [0, 1) number `index` (0..5) of a hash.</summary>
	private static double Unit01(ulong hash, int index) => ((hash >> (index * 10)) & 1023UL) / 1024.0;

	/// <summary>
	/// Unit-sphere direction for face coordinates, in double precision.
	/// The tangent warp evens out cell sizes between face centers and corners.
	/// </summary>
	private static (double, double, double) Unit(int face, double u, double v)
	{
		double s = Math.Tan(u * Math.PI / 4.0);
		double t = Math.Tan(v * Math.PI / 4.0);
		Vector3 n = Faces[face][0];
		Vector3 ua = Faces[face][1];
		Vector3 va = Faces[face][2];
		// Face axes only hold 0 and +-1, so these products are exact.
		double x = n.X + ua.X * s + va.X * t;
		double y = n.Y + ua.Y * s + va.Y * t;
		double z = n.Z + ua.Z * s + va.Z * t;
		double length = Math.Sqrt(x * x + y * y + z * z);
		return (x / length, y / length, z / length);
	}

	/// <summary>Absolute position at height h over the ellipsoid.</summary>
	private (double, double, double) Surface(double dx, double dy, double dz, double h)
	{
		double nx = dx / _a;
		double ny = dy / _b;
		double nz = dz / _a;
		double scale = h / Math.Sqrt(nx * nx + ny * ny + nz * nz);
		return (dx * _a + nx * scale, dy * _b + ny * scale, dz * _a + nz * scale);
	}

	/// <summary>Fraction of a wavelength that the sample spacing can represent.</summary>
	private static double Fade(double wavelength, double spacing) =>
		spacing <= 0.0 ? 1.0 : Math.Clamp(wavelength / (spacing * 2.0) - 1.0, 0.0, 1.0);

	private static double SmoothStep(double from, double to, double x)
	{
		double t = Math.Clamp((x - from) / (to - from), 0.0, 1.0);
		return t * t * (3.0 - 2.0 * t);
	}

	private static double Lerp(double from, double to, double weight) => from + (to - from) * weight;

	private static double Wrap(double value, double min, double max)
	{
		double range = max - min;
		return value - range * Math.Floor((value - min) / range);
	}

	private static double RadToDeg(double radians) => radians * (180.0 / Math.PI);
}
