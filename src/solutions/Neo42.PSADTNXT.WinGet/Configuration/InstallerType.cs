namespace PSADTNXT.WinGet.Configuration
{
	/// <summary>
	/// The WinGet installer type. Origin: installer manifest, <c>InstallerType</c>.
	/// </summary>
	/// <remarks>
	/// Read as numeric value by the JSON serializer, so do not reorder the members. <see cref="Unknown"/> is not part of the WinGet schema.
	/// </remarks>
	public enum InstallerType
	{
		Unknown,
		Exe,
		Msi,
		Msix,
		Zip,
		Appx,
		Inno,
		Nullsoft,
		Wix,
		Burn,
		Portable,
		Font,
	}
}
