using System;
using System.ComponentModel.DataAnnotations;
using System.IO;
using System.Runtime.Serialization.Json;
using System.Text;
using PSADT.Types;
using PSADTNXT.Application;
using PSADTNXT.Extensions;

namespace PSADTNXT.WinGet.Correlation
{
	/// <summary>
	/// The application installed by a WinGet package. It is stored in the package cache, so the package can find the application again to uninstall it.
	/// </summary>
	public sealed class NxtCorrelationRecord
	{
		/// <summary>The name of the record file.</summary>
		public const string FileName = "neo42WingetCorrelation.json";

		/// <summary>The application store, e.g. <c>ARP64</c>.</summary>
		[Required]
		[EnumDataType(typeof(ApplicationStore))]
		public string Store { get; set; } = null!;

		/// <summary>The name of the uninstall registry key.</summary>
		[Required]
		public string Identifier { get; set; } = null!;

		/// <summary>The display name after the installation. For information only.</summary>
		public string? DisplayName { get; set; }

		/// <summary>The publisher after the installation. For information only.</summary>
		public string? Publisher { get; set; }

		/// <summary>The display version after the installation. For information only.</summary>
		public string? DisplayVersion { get; set; }

		public static NxtCorrelationRecord FromApplication(InstalledApplication application)
		{
			return new NxtCorrelationRecord
			{
				Store = (application ?? throw new ArgumentNullException(nameof(application))).GetApplicationStore().ToString(),
				Identifier = application.PSChildName,
				DisplayName = application.DisplayName,
				Publisher = application.Publisher,
				DisplayVersion = application.DisplayVersion
			};
		}

		/// <summary>
		/// Reads and validates a record from a JSON file.
		/// </summary>
		/// <exception cref="ValidationException">A value is invalid, e.g. a required value is empty.</exception>
		public static NxtCorrelationRecord Load(string path)
		{
			using var stream = new MemoryStream(Encoding.UTF8.GetBytes(File.ReadAllText(path)));
			if (new DataContractJsonSerializer(typeof(NxtCorrelationRecord)).ReadObject(stream) is not NxtCorrelationRecord record)
			{
				throw new InvalidOperationException("Could not parse the input data as NxtCorrelationRecord.");
			}
			Validator.ValidateObject(record, new ValidationContext(record), validateAllProperties: true);
			return record;
		}

		/// <summary>
		/// Writes the record to a JSON file. An existing file is replaced.
		/// </summary>
		public void Save(string path)
		{
			using var stream = new MemoryStream();
			new DataContractJsonSerializer(typeof(NxtCorrelationRecord)).WriteObject(stream, this);
			File.WriteAllBytes(path, stream.ToArray());
		}
	}
}
