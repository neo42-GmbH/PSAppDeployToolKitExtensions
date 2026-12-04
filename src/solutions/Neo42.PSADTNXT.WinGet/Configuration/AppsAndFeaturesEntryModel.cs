namespace PSADTNXT.WinGet.Configuration
{
	public sealed record AppsAndFeaturesEntryModel
	{
		public string? DisplayName { get; set; }

		public string? DisplayVersion { get; set; }

		public string? Publisher { get; set; }

		public string? ProductCode { get; set; }

		public string? UpgradeCode { get; set; }

		public InstallerType? InstallerType { get; set; }
	}
}
