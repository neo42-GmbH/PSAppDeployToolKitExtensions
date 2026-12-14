namespace PSADTNXT.WinGet.Configuration
{
	/// <summary>
	/// An Apps &amp; Features entry of the installed application. Origin: installer manifest, an item of <c>AppsAndFeaturesEntries</c>.
	/// </summary>
	public sealed record AppsAndFeaturesEntryModel
	{
		/// <summary>Origin: <c>AppsAndFeaturesEntries[].DisplayName</c>.</summary>
		public string? DisplayName { get; set; }

		/// <summary>Origin: <c>AppsAndFeaturesEntries[].DisplayVersion</c>.</summary>
		public string? DisplayVersion { get; set; }

		/// <summary>Origin: <c>AppsAndFeaturesEntries[].Publisher</c>. Falls back to <see cref="WinGetConfigModel.Publisher"/> if empty.</summary>
		public string? Publisher { get; set; }

		/// <summary>Origin: <c>AppsAndFeaturesEntries[].ProductCode</c>.</summary>
		public string? ProductCode { get; set; }

		/// <summary>Origin: <c>AppsAndFeaturesEntries[].UpgradeCode</c>.</summary>
		public string? UpgradeCode { get; set; }

		/// <summary>Origin: <c>AppsAndFeaturesEntries[].InstallerType</c>, if it differs from the installer.</summary>
		public InstallerType? InstallerType { get; set; }
	}
}
