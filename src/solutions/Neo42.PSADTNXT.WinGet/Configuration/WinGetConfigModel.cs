using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using System.IO;
using System.Runtime.Serialization.Json;
using System.Text;

namespace PSADTNXT.WinGet.Configuration
{
	/// <summary>
	/// The WinGet manifest values of a neo42 WinGet package, read from <c>neo42WingetConfig.json</c>.
	/// </summary>
	/// <remarks>
	/// Taken unchanged from the WinGet manifest, as the package configuration may alter the application name and vendor of the session.
	/// </remarks>
	public sealed class WinGetConfigModel
	{
		/// <summary>The package name. Origin: defaultLocale manifest, <c>PackageName</c>.</summary>
		[Required]
		public string PackageName { get; set; } = null!;

		/// <summary>The package publisher. Origin: defaultLocale manifest, <c>Publisher</c>.</summary>
		[Required]
		public string Publisher { get; set; } = null!;

		/// <summary>The installer product code. Origin: installer manifest, <c>ProductCode</c>.</summary>
		public string? ProductCode { get; set; }

		/// <summary>The MSIX/AppX package family name. Origin: installer manifest, <c>PackageFamilyName</c>.</summary>
		public string? PackageFamilyName { get; set; }

		/// <summary>The minimum Windows version. Origin: installer manifest, <c>MinimumOSVersion</c>.</summary>
		public string? MinimumOSVersion { get; set; }

		/// <summary>The Apps &amp; Features entries of the installer. Origin: installer manifest, <c>AppsAndFeaturesEntries</c>.</summary>
		public List<AppsAndFeaturesEntryModel>? AppsAndFeaturesEntries { get; set; }

		/// <summary>
		/// Whether the installer requires an install location. The path is defined by the package configuration. Origin: installer manifest, <c>InstallLocationRequired</c>.
		/// </summary>
		public bool? InstallLocationRequired { get; set; }

		/// <summary>The switches of the installer. Origin: installer manifest, <c>InstallerSwitches</c>.</summary>
		public InstallerSwitchesModel? InstallerSwitches { get; set; }

		/// <summary>
		/// Reads and validates the model from a <c>neo42WingetConfig.json</c> file.
		/// </summary>
		/// <param name="path">The path of the JSON file.</param>
		/// <exception cref="InvalidOperationException">The file cannot be parsed.</exception>
		/// <exception cref="ValidationException">A value is invalid, e.g. a required value is empty.</exception>
		public static WinGetConfigModel Create(string path)
		{
			var json = File.ReadAllText(path);
			var serializer = new DataContractJsonSerializer(typeof(WinGetConfigModel));
			using var ms = new MemoryStream(Encoding.UTF8.GetBytes(json));
			if (serializer.ReadObject(ms) is not WinGetConfigModel model)
			{
				throw new InvalidOperationException("Could not parse the input data as WinGetConfigModel.");
			}
			Validator.ValidateObject(model, new ValidationContext(model), validateAllProperties: true);
			return model;
		}
	}
}
