using System;
using System.Collections.Generic;
using Godot;

/// <summary>
/// Climate (moisture and temperature) and the placement of plants that follows
/// from it. The shaders get the same climate through vertex attributes.
/// </summary>
public partial class TerrainGenerator
{
	// Plant kinds, in the order of plant_meshes.gd.
	private const int Conifer = 0, Broadleaf = 1, Tropical = 2, Savanna = 3, Bush = 4, Grass = 5, Rock = 6;
	private const int PlantKinds = 7;

	/// <summary>Floats per MultiMesh instance: 3x4 transform and a color.</summary>
	private const int Stride = 16;

	private bool _living, _tidallyLocked;
	private double _temperature, _temperatureContrast, _lapseRate, _waterCoverage;
	// Temperatures where life grows, and how dense: they depend on its chemistry.
	private double _lifeMin = 263.0, _lifeMax = 330.0, _treeDensity = 1.0, _coverDensity = 1.0, _moistureBias;

	private void SetupClimate(GodotObject parameters)
	{
		double Read(string name) => parameters.Get(name).AsDouble();

		_living = parameters.Call("is_living").AsBool();
		var window = parameters.Call("life_window").AsVector2();
		_lifeMin = window.X;
		_lifeMax = window.Y;
		_treeDensity = parameters.Call("tree_density").AsDouble();
		_coverDensity = parameters.Call("cover_density").AsDouble();
		_moistureBias = parameters.Call("moisture_bias").AsDouble();
		_tidallyLocked = parameters.Get("tidally_locked").AsBool();
		_temperature = Read("temperature");
		_temperatureContrast = Read("temperature_contrast");
		_lapseRate = parameters.Call("lapse_rate").AsDouble();
		_waterCoverage = Read("water_coverage");
	}

	/// <summary>Regional temperature variation, about -0.9..0.9.</summary>
	private double Weather(double dx, double dy, double dz) =>
		Noise3.Sample(dx * 7.0, dy * 7.0, dz * 7.0, _keys[20])
		+ 0.5 * Noise3.Sample(dx * 19.0, dy * 19.0, dz * 19.0, _keys[21])
		+ 0.25 * Noise3.Sample(dx * 53.0, dy * 53.0, dz * 53.0, _keys[22]);

	/// <summary>Moisture 0..1. `continent` is the height of the continent noise over the coast.</summary>
	private double Moisture(double dx, double dy, double dz, double continent) =>
		_living ? Math.Clamp(RawMoisture(dx, dy, dz, continent) + _moistureBias, 0.0, 1.0) : 0.0;

	/// <summary>Moisture whether or not anything grows with it: it also rains on dead worlds.</summary>
	private double RawMoisture(double dx, double dy, double dz, double continent)
	{
		double band;
		if (_tidallyLocked)
			band = Lerp(0.25, 0.8, Math.Max(dx, 0.0));
		else
		{
			// Rainy equator, desert belts near 25 degrees, rainy middle latitudes.
			double lat = Math.Abs(Math.Asin(Math.Clamp(dy, -1.0, 1.0))) * (180.0 / Math.PI);
			if (lat < 25.0)
				band = Lerp(0.88, 0.28, SmoothStep(5.0, 25.0, lat));
			else if (lat < 50.0)
				band = Lerp(0.28, 0.68, SmoothStep(27.0, 50.0, lat));
			else
				band = Lerp(0.68, 0.35, SmoothStep(60.0, 85.0, lat));
		}
		double inland = SmoothStep(0.03, 0.45, continent);
		double noise = 0.35 * Noise3.Sample(dx * 3.1, dy * 3.1, dz * 3.1, _keys[23])
			+ 0.22 * Noise3.Sample(dx * 17.0, dy * 17.0, dz * 17.0, _keys[22] + 77)
			+ 0.15 * Noise3.Sample(dx * 190.0, dy * 190.0, dz * 190.0, _keys[21] + 99);
		double moisture = (band - 0.22 * inland + noise) * Lerp(0.65, 1.15, _waterCoverage);
		return Math.Clamp(moisture, 0.0, 1.0);
	}

	/// <summary>Same formula as surface_temperature in surface.gdshaderinc.</summary>
	private double Temperature(double dx, double dy, double weather, double above)
	{
		double heating = _tidallyLocked ? Math.Max(dx, 0.0) - 0.25 : 0.33 - dy * dy;
		return _temperature + _temperatureContrast * heating + weather * 12.0
			- _lapseRate * Math.Max(above, 0.0) / 1000.0;
	}

	/// <summary>(moisture, weather) in a unit direction.</summary>
	public Vector2 ClimateAt(double dx, double dy, double dz)
	{
		HeightAndContinent(dx, dy, dz, 20000.0, out double continent);
		return new Vector2((float)Moisture(dx, dy, dz, continent), (float)Weather(dx, dy, dz));
	}

	/// <summary>
	/// Plants inside a quadtree cell, as MultiMesh buffers relative to the cell
	/// center. Trees are placed on the cells of `baseLevel`, so a coarser cell
	/// holds exactly the same trees as its descendants.
	/// </summary>
	/// <param name="spacing">Mean distance between candidate plants, meters.</param>
	/// <param name="undergrowth">Grass and bushes instead of trees.</param>
	/// <param name="seaLevel">Nothing grows below it.</param>
	/// <param name="keep">Share of the trees kept, always the same ones; the
	/// rest of them grow to cover about the same ground. For distant rings.</param>
	public Godot.Collections.Dictionary GeneratePlants(
		int face, int level, int ix, int iy, int baseLevel, double spacing, bool undergrowth, double seaLevel,
		double keep)
	{
		var buffers = new List<float>[PlantKinds];
		for (int i = 0; i < PlantKinds; i++)
			buffers[i] = new List<float>();

		double span = 2.0 / (1L << level);
		var (mx, my, mz) = Unit(face, -1.0 + span * (ix + 0.5), -1.0 + span * (iy + 0.5));
		var (ox, oy, oz) = Surface(mx, my, mz, Height(mx, my, mz, spacing));

		int children = 1 << Math.Max(baseLevel - level, 0);
		// A dead world has nothing to show in the distant layer.
		if (!_living && children > 1)
			children = 0;
		for (int cy = 0; cy < children; cy++)
			for (int cx = 0; cx < children; cx++)
				PlantCell(face, Math.Max(level, baseLevel), (long)ix * children + cx, (long)iy * children + cy,
					spacing, undergrowth, seaLevel, keep, ox, oy, oz, buffers);

		var result = new Godot.Collections.Array();
		foreach (var buffer in buffers)
			result.Add(buffer.ToArray());
		return new Godot.Collections.Dictionary
		{
			{ "center", new[] { ox, oy, oz } },
			{ "buffers", result },
		};
	}

	private void PlantCell(
		int face, int level, long ix, long iy, double spacing, bool undergrowth, double seaLevel, double keep,
		double ox, double oy, double oz, List<float>[] buffers)
	{
		// Grown so that fewer crowns cover about as much.
		double thinned = Math.Pow(keep, -0.35);
		double span = 2.0 / (1L << level);
		double u0 = -1.0 + span * ix;
		double v0 = -1.0 + span * iy;
		double size = _a * span * Math.PI / 4.0;
		int count = Math.Max(1, (int)Math.Round(size / spacing));

		// Climate at the corners, interpolated for each plant.
		var moisture = new double[4];
		var weather = new double[4];
		for (int corner = 0; corner < 4; corner++)
		{
			var (dx, dy, dz) = Unit(face, u0 + span * (corner & 1), v0 + span * (corner >> 1));
			HeightAndContinent(dx, dy, dz, size, out double continent);
			moisture[corner] = Moisture(dx, dy, dz, continent);
			weather[corner] = Weather(dx, dy, dz);
		}

		Rocks(face, level, ix, iy, size, undergrowth, seaLevel, ox, oy, oz, buffers[Rock]);
		if (!_living)
			return;

		long key = _keys[undergrowth ? 14 : 13] + face * 977L + level * 131L;
		double lifeSpan = _lifeMax - _lifeMin;
		for (int j = 0; j < count; j++)
		{
			for (int i = 0; i < count; i++)
			{
				ulong h = Hash(ix * count + i, iy * count + j, face, key);
				if (keep < 1.0 && Unit01(Hash(ix * count + i, iy * count + j, face + 3, key), 0) >= keep)
					continue;
				double fx = (i + Unit01(h, 0)) / count;
				double fy = (j + Unit01(h, 1)) / count;
				double m = Lerp(Lerp(moisture[0], moisture[1], fx), Lerp(moisture[2], moisture[3], fx), fy);
				double w = Lerp(Lerp(weather[0], weather[1], fx), Lerp(weather[2], weather[3], fx), fy);
				var (dx, dy, dz) = Unit(face, u0 + span * fx, v0 + span * fy);

				// Cheap rejection before the expensive height: warmest case.
				double warmest = Temperature(dx, dy, w, 0.0);
				if (warmest < _lifeMin || warmest > _lifeMax + 15.0)
					continue;

				// Woods and clearings.
				double px = dx * _a, py = dy * _a, pz = dz * _a;
				double patch = Noise3.Sample(px / 320.0, py / 320.0, pz / 320.0, _keys[12])
					+ 0.5 * Noise3.Sample(px / 75.0, py / 75.0, pz / 75.0, _keys[11]);
				double wet = m + 0.22 * patch;
				double forest = SmoothStep(0.45, 0.68, wet);
				double cover = SmoothStep(0.16, 0.42, wet);
				double chance = undergrowth ? cover * (1.0 - 0.55 * forest) * _coverDensity
					: (forest * 0.9 + cover * 0.025) * _treeDensity;
				double roll = Unit01(h, 2);
				bool shrub = Unit01(h, 3) < (undergrowth ? 0.008 : 0.0);
				if (undergrowth)
					chance = Math.Max(chance, 0.015 * SmoothStep(0.05, 0.2, wet) * _coverDensity);
				if (roll >= chance)
					continue;

				double height = Ground(dx, dy, dz, 2.0, out _, out double fresh);
				if (fresh > -1.0)
					continue;                   // river, lake or their edge
				bool sea = seaLevel > -1.0e8;
				if (sea && height < seaLevel + (undergrowth ? 1.5 : 4.0))
					continue;
				double temperature = Temperature(dx, dy, w, sea ? height - seaLevel : height);
				if (temperature < _lifeMin + (undergrowth ? 2.0 : 7.0) || temperature > _lifeMax)
					continue;

				int kind;
				if (undergrowth)
					kind = shrub || wet < 0.22 || temperature < _lifeMin + 7.0 ? Bush : Grass;
				else if (temperature < _lifeMin + lifeSpan * (0.27 + 0.12 * (Unit01(h, 4) - 0.5)))
					kind = Conifer;
				else if (temperature < _lifeMin + lifeSpan * (0.45 + 0.09 * (Unit01(h, 4) - 0.5)))
					kind = Broadleaf;
				else
					kind = wet > 0.62 ? Tropical : Savanna;

				// Individual variation; the size of the species is in its mesh.
				double scale = 0.65 + 0.7 * Unit01(h, 5);
				// Plants near the cold limit stay small.
				scale *= Lerp(0.5, 1.0, SmoothStep(268.0, 279.0, temperature));
				scale *= thinned;
				AddInstance(buffers[kind], dx, dy, dz, height - 0.15 * scale, ox, oy, oz,
					scale, Hash(iy * count + j, ix * count + i, face + 7, key));
			}
		}
	}

	/// <summary>Loose rocks: pebbles near the observer, boulders further out.</summary>
	private void Rocks(
		int face, int level, long ix, long iy, double size, bool small, double seaLevel,
		double ox, double oy, double oz, List<float> buffer)
	{
		double span = 2.0 / (1L << level);
		double spacing = small ? 2.6 : 14.0;
		int count = Math.Max(1, (int)Math.Round(size / spacing));
		long key = _keys[small ? 14 : 13] + 8191L + face * 977L + level * 131L;
		// Dead worlds are strewn with rubble; vegetation buries most of it.
		double abundance = _living ? 0.12 : 0.5;
		var (mx, my, mz) = Unit(face, -1.0 + span * (ix + 0.5), -1.0 + span * (iy + 0.5));
		double field = Noise3.Sample(mx * _a / 420.0, my * _a / 420.0, mz * _a / 420.0, _keys[12] + 51);
		abundance *= Math.Clamp(0.55 + 1.6 * field, 0.08, 1.6);
		for (int j = 0; j < count; j++)
		{
			for (int i = 0; i < count; i++)
			{
				ulong h = Hash(ix * count + i, iy * count + j, face, key);
				if (Unit01(h, 0) >= abundance)
					continue;
				double fx = (i + Unit01(h, 1)) / count;
				double fy = (j + Unit01(h, 2)) / count;
				var (dx, dy, dz) = Unit(face, -1.0 + span * (ix + fx), -1.0 + span * (iy + fy));
				double height = Ground(dx, dy, dz, 2.0, out _, out double fresh);
				if (fresh > -0.5 || (seaLevel > -1.0e8 && height < seaLevel + 0.2))
					continue;
				// Many small ones, few large.
				double roll = Unit01(h, 3);
				double scale = small ? 0.06 + 0.45 * Math.Pow(roll, 3.0) : 0.35 + 2.6 * Math.Pow(roll, 4.0);
				AddInstance(buffer, dx, dy, dz, height - 0.2 * scale, ox, oy, oz,
					scale, Hash(iy * count + j, ix * count + i, face + 11, key));
			}
		}
	}

	private void AddInstance(
		List<float> buffer, double dx, double dy, double dz, double height,
		double ox, double oy, double oz, double scale, ulong h)
	{
		var (px, py, pz) = Surface(dx, dy, dz, height);
		var up = new Vector3((float)(dx / _a), (float)(dy / _b), (float)(dz / _a)).Normalized();
		var side = Math.Abs(up.Y) < 0.99f ? Vector3.Up.Cross(up).Normalized() : Vector3.Right;
		var basis = new Basis(side, up, side.Cross(up));
		basis = new Basis(up, (float)(Unit01(h, 0) * Math.Tau)) * basis;

		float s = (float)scale;
		Vector3 x = basis.Column0 * s, y = basis.Column1 * s, z = basis.Column2 * s;
		float shade = (float)(0.78 + 0.4 * Unit01(h, 1));
		float hue = (float)(0.16 * (Unit01(h, 2) - 0.5));
		Span<float> values = stackalloc float[Stride]
		{
			x.X, y.X, z.X, (float)(px - ox),
			x.Y, y.Y, z.Y, (float)(py - oy),
			x.Z, y.Z, z.Z, (float)(pz - oz),
			shade + hue, shade, shade - hue, 1.0f,
		};
		foreach (float value in values)
			buffer.Add(value);
	}
}
