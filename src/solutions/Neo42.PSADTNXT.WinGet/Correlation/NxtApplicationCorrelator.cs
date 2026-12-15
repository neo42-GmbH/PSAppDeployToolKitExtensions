using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using PSADT.Types;
using PSADTNXT.Application;
using PSADTNXT.Extensions;
using PSADTNXT.WinGet.Configuration;

namespace PSADTNXT.WinGet.Correlation
{
	/// <summary>
	/// Identifies the application registered by a WinGet installer like WinGet (ARPCorrelation.cpp, CorrelateForNewlyInstalled).
	/// </summary>
	/// <remarks>
	/// Unlike WinGet, applications that existed before are only scored as a last resort and only if they have the expected version.
	/// WinGet always scores them and only rates them lower, so 'SQL Server Management Studio 21' could be taken for version 22.
	/// This result is used to uninstall, so it must not be a foreign application.
	/// </remarks>
	public sealed class NxtApplicationCorrelator
	{
		private readonly WinGetConfigModel _model;

		private readonly InstalledApplication? _knownApplication;

		private readonly TimeSpan _settleTime;

		// The registry path and version of all applications before the installation
		private HashSet<string>? _snapshot;

		private string? _candidatePath;

		private DateTime _candidateSince;

		/// <summary>The lookup criteria based on the manifest.</summary>
		public NxtApplicationCriteria Criteria { get; }

		/// <summary>Whether the applications before the installation are known.</summary>
		public bool HasSnapshot => _snapshot is not null;

		/// <summary>The application identified by the last call of <see cref="Correlate"/>, or <see langword="null"/>.</summary>
		public InstalledApplication? Application { get; private set; }

		/// <summary>The reason for the last correlation result. Intended for logging.</summary>
		public string Reason { get; private set; } = string.Empty;

		/// <param name="model">The WinGet manifest values of the package.</param>
		/// <param name="criteria">The lookup criteria based on the manifest.</param>
		/// <param name="knownApplication">The application a previous deployment of the package installed. Used if the installer does not register a better match, e.g. if it reinstalls the same version.</param>
		public NxtApplicationCorrelator(WinGetConfigModel model, NxtApplicationCriteria criteria, InstalledApplication? knownApplication)
			: this(model, criteria, knownApplication, TimeSpan.FromSeconds(5))
		{
		}

		/// <param name="model">The WinGet manifest values of the package.</param>
		/// <param name="criteria">The lookup criteria based on the manifest.</param>
		/// <param name="knownApplication">The application a previous deployment of the package installed.</param>
		/// <param name="settleTime">
		/// How long a scored application has to stay the best one, if nothing matches the criteria.
		/// Installers may register components before the application itself.
		/// </param>
		public NxtApplicationCorrelator(WinGetConfigModel model, NxtApplicationCriteria criteria, InstalledApplication? knownApplication, TimeSpan settleTime)
		{
			_model = model ?? throw new ArgumentNullException(nameof(model));
			Criteria = criteria ?? throw new ArgumentNullException(nameof(criteria));
			_knownApplication = knownApplication;
			_settleTime = settleTime;
		}

		/// <summary>
		/// Remembers the applications that are registered before the installer is started.
		/// </summary>
		/// <param name="applications">All registered applications.</param>
		public void CaptureSnapshot(IEnumerable<InstalledApplication> applications)
		{
			_snapshot = new HashSet<string>(applications.Select(GetSnapshotKey), StringComparer.OrdinalIgnoreCase);
			_candidatePath = null;
			Application = null;
			Reason = string.Empty;
		}

		/// <summary>
		/// Identifies the application registered by the installer. May be called repeatedly until a result is available.
		/// </summary>
		/// <param name="applications">All registered applications.</param>
		/// <param name="matches">The applications that match the <see cref="Criteria"/>.</param>
		/// <returns>The identified application, or <see langword="null"/>.</returns>
		public InstalledApplication? Correlate(IEnumerable<InstalledApplication> applications, IEnumerable<InstalledApplication> matches)
		{
			AssertSnapshot();

			var registered = applications.ToList();
			var changed = registered
				.Where(app => IsNewOrUpdated(app) && IsVisible(app))
				.ToList();
			var matched = matches.ToList();
			var changedMatches = matched.Where(match => changed.Any(app => IsSameEntry(app, match))).ToList();

			Application = null;
			if (changedMatches.Count == 1)
			{
				Reason = "manifest match, new or updated";
				Application = changedMatches[0];
			}
			else if (matched.Count == 1)
			{
				Reason = "manifest match, not new or updated";
				Application = matched[0];
			}
			else
			{
				var best = GetBestMatch(changed, "new or updated application") ?? GetKnownApplication(registered);
				if (matched.Count > 0 || IsSettled(best))
				{
					Application = best;
				}
			}

			return Application;
		}

		/// <summary>
		/// Identifies the application among all registered ones that have the expected version, including the ones that existed before the installation.
		/// Intended as last resort if <see cref="Correlate"/> has no result, e.g. because the same version was already installed without the package.
		/// </summary>
		/// <param name="applications">All registered applications.</param>
		/// <param name="targetVersion">The expected version. Without it, there is no result.</param>
		/// <param name="versionMatchMode">How the versions are compared.</param>
		/// <returns>The identified application, or <see langword="null"/>.</returns>
		public InstalledApplication? CorrelateByVersion(IEnumerable<InstalledApplication> applications, NxtVersion? targetVersion, VersionMatchMode versionMatchMode)
		{
			AssertSnapshot();

			var previousReason = Reason;
			Application = targetVersion is null
				? null
				: GetBestMatch(
					applications.Where(app =>
						IsVisible(app) && NxtVersion.TryParse(app.DisplayVersion, out var version) && version.CompareTo(targetVersion, versionMatchMode) == 0
					).ToList(),
					$"application with the version {targetVersion}"
				);
			if (Application is null && targetVersion is not null)
			{
				Reason = $"{previousReason}; {Reason}";
			}

			return Application;
		}

		private InstalledApplication? GetBestMatch(List<InstalledApplication> candidates, string description)
		{
			if (candidates.Count == 0)
			{
				Reason = $"no {description}";
				return null;
			}

			var measures = candidates
				.Select(app => (
					Application: app,
					Score: NxtCorrelationScore.Calculate(_model.PackageName, _model.Publisher, app.DisplayName, app.Publisher, IsNewOrUpdated(app))
				))
				.OrderByDescending(measure => measure.Score)
				.ToList();
			var scores = string.Join(", ", measures.Select(
				measure => $"{measure.Application.DisplayName}: {measure.Score.ToString("0.00", CultureInfo.InvariantCulture)}"
			));

			if (measures[0].Score < NxtCorrelationScore.MatchingThreshold)
			{
				Reason = $"the best score is below the threshold ({scores})";
				return null;
			}
			if (measures.Count > 1 && measures[0].Score - measures[1].Score < NxtCorrelationScore.MinimumDifferentiationThreshold)
			{
				Reason = $"the best scores are not significantly different ({scores})";
				return null;
			}

			Reason = $"best {description} ({scores})";
			return measures[0].Application;
		}

		private InstalledApplication? GetKnownApplication(List<InstalledApplication> registered)
		{
			var known = _knownApplication is null ? null : registered.FirstOrDefault(app => IsSameEntry(app, _knownApplication));
			if (known is not null)
			{
				Reason = $"installed by a previous deployment of this package, {Reason}";
			}

			return known;
		}

		private bool IsSettled(InstalledApplication? candidate)
		{
			if (!string.Equals(_candidatePath, candidate?.PSPath, StringComparison.OrdinalIgnoreCase))
			{
				_candidatePath = candidate?.PSPath;
				_candidateSince = DateTime.UtcNow;
			}

			return DateTime.UtcNow - _candidateSince >= _settleTime;
		}

		private void AssertSnapshot()
		{
			if (_snapshot is null)
			{
				throw new InvalidOperationException("The applications before the installation are unknown. Call CaptureSnapshot first.");
			}
		}

		private bool IsNewOrUpdated(InstalledApplication application)
		{
			return !_snapshot!.Contains(GetSnapshotKey(application));
		}

		// Like in the criteria, system components are ignored, except the ones hidden by a package
		private static bool IsVisible(InstalledApplication application)
		{
			return !application.SystemComponent || application.IsHiddenByPackage();
		}

		private static bool IsSameEntry(InstalledApplication first, InstalledApplication second)
		{
			return string.Equals(GetEntryKey(first), GetEntryKey(second), StringComparison.OrdinalIgnoreCase);
		}

		private static string GetSnapshotKey(InstalledApplication application)
		{
			return $"{GetEntryKey(application)}|{application.DisplayVersion}";
		}

		// The architecture is part of the key, as the path may not reflect the registry view
		private static string GetEntryKey(InstalledApplication application)
		{
			return $"{application.Is64BitApplication}|{application.PSPath}";
		}
	}
}
