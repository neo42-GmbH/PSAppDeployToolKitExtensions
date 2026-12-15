using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace PSADTNXT.WinGet.Text
{
	/// <summary>
	/// Normalizes application and publisher names like the WinGet name normalization (NameNormalization.cpp, NormalizationInitial),
	/// which WinGet uses to correlate installed applications with packages by name and publisher.
	/// </summary>
	/// <remarks>
	/// WinGet uses ICU regular expressions with case-insensitive matching, where \p{Lu} also matches lower case letters.
	/// In .NET this is not the case, so \p{Lu} is replaced by [\p{Lu}\p{Ll}].
	/// </remarks>
	public static class NxtNameNormalizer
	{
		private const RegexOptions Options = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;

		private const string Upper = @"[\p{Lu}\p{Ll}]";

		#region Shared expressions

		// Delimited versions, e.g. 'v1.2.3' or '2015-2022'
		private static readonly Regex _versionDelimited = new(@"((?<!\p{L})(?:V|VER|VERSI(?:O|Ó)N|VERSÃO|VERSIE|WERSJA|BUILD|RELEASE|RC|SP)\P{L}?)?\p{Nd}+([\p{Po}\p{Pd}\p{Pc}]\p{Nd}?(RC|B|A|R|SP|K)?\p{Nd}+)+([\p{Po}\p{Pd}\p{Pc}]?[\p{L}\p{Nd}]+)*", Options);

		// Versions with a prefix, e.g. 'v2' or 'build 5'
		private static readonly Regex _version = new(@"(FOR\s)?(?<!\p{L})(?:P|V|R|VER|VERSI(?:O|Ó)N|VERSÃO|VERSIE|WERSJA|BUILD|RELEASE|RC|SP)(?:\P{L}|\P{L}\p{L})?(\p{Nd}|\.\p{Nd})+(?:RC|B|A|R|V|SP)?\p{Nd}?", Options);

		// Text in parentheses or brackets, if they are not nested
		private static readonly Regex _nonNestedBracket = new(@"\([^\(\)]*\)|\[[^\[\]]*\]", Options);

		// Text enclosed in brackets or quotes
		private static readonly Regex _bracketEnclosed = new(@"(?:\p{Ps}.*\p{Pe}|"".*"")", Options);

		// Protocols of URIs
		private static readonly Regex _uriProtocol = new(@"(?<!\p{L})(?:http[s]?|ftp):\/\/", Options);

		private static readonly Regex _nonLettersAndDigits = new(@"[^\p{L}\p{Nd}]", Options);

		// Legal entity suffixes
		private static readonly HashSet<string> _legalEntitySuffixes = new(StringComparer.OrdinalIgnoreCase)
		{
			// Acronyms
			"AB", "AD", "AG", "APS", "AS", "ASA", "BV", "CO", "CV", "DOO", "eV", "GES", "GESMBH", "GMBH", "INC", "KG",
			"KS", "PS", "LLC", "LP", "LTD", "LTDA", "MBH", "NV", "PLC", "SL", "PTY", "PVT", "SA", "SARL",
			"SC", "SCA", "SP", "SPA", "SRL", "SRO",
			// Words
			"COMPANY", "CORP", "CORPORATION", "HOLDING", "HOLDINGS", "INCORPORATED", "LIMITED", "SUBSIDIARY"
		};

		#endregion

		#region Name expressions

		// Architectures, checked in this order because some are superstrings of others
		private static readonly Regex[] _architectures =
		[
			new(@"(?<=^|[^\p{L}\p{Nd}])((64[\\\/]32|32[\\\/]64)[\p{Pd}\p{Pc}\p{Z}]?BIT)S?(?:\sEDITION)?", Options),
			new(@"(?<=^|[^\p{L}\p{Nd}])(X64|AMD64|X86([\p{Pd}\p{Pc}]64))(?=\P{Nd}|$)(?:\sEDITION)?", Options),
			new(@"(?<=^|[^\p{L}\p{Nd}])(64[\p{Pd}\p{Pc}\p{Z}]?BIT)S?(?:\sEDITION)?", Options),
			new(@"(?<=^|[^\p{L}\p{Nd}])(X32|X86)(?=\P{Nd}|$)(?:\sEDITION)?", Options),
			new(@"(?<=^|[^\p{L}\p{Nd}])(32[\p{Pd}\p{Pc}\p{Z}]?BIT)S?(?:\sEDITION)?", Options),
			new(@"(?<=^|[^\p{L}\p{Nd}])(ARM64|AARCH64)(?=\P{Nd}|$)(?:\sEDITION)?", Options),
			new(@"(?<=^|[^\p{L}\p{Nd}])(ARM32)(?=\P{Nd}|$)(?:\sEDITION)?", Options),
		];

		private static readonly Regex _locale = new($@"(?<![A-Z])((?:{Upper}{{2,3}}(-(CANS|CYRL|LATN|MONG))?-{Upper}{{2}})(?![A-Z])(?:-VALENCIA)?)", Options);

		private static readonly HashSet<string> _locales = new(StringComparer.OrdinalIgnoreCase)
		{
			"AF-ZA", "AM-ET", "AR-AE", "AR-BH", "AR-DZ", "AR-EG", "AR-IQ", "AR-JO", "AR-KW", "AR-LB", "AR-LY",
			"AR-MA", "ARN-CL", "AR-OM", "AR-QA", "AR-SA", "AR-SY", "AR-TN", "AR-YE", "AS-IN", "BA-RU", "BE-BY",
			"BG-BG", "BN-BD", "BN-IN", "BO-CN", "BR-FR", "CA-ES", "CA-ES-VALENCIA",
			"CO-FR", "CS-CZ", "CY-GB", "DA-DK", "DE-AT",
			"DE-CH", "DE-DE", "DE-LI", "DE-LU", "DSB-DE", "DV-MV", "EL-GR", "EN-AU", "EN-BZ", "EN-CA", "EN-GB",
			"EN-IE", "EN-IN", "EN-JM", "EN-MY", "EN-NZ", "EN-PH", "EN-SG", "EN-TT", "EN-US", "EN-ZA", "EN-ZW",
			"ES-AR", "ES-BO", "ES-CL", "ES-CO", "ES-CR", "ES-DO", "ES-EC", "ES-ES", "ES-GT", "ES-HN", "ES-MX",
			"ES-NI", "ES-PA", "ES-PE", "ES-PR", "ES-PY", "ES-SV", "ES-US", "ES-UY", "ES-VE", "ET-EE", "EU-ES",
			"FA-IR", "FI-FI", "FIL-PH", "FO-FO", "FR-BE", "FR-CA", "FR-CH", "FR-FR", "FR-LU", "FR-MC", "FY-NL",
			"GA-IE", "GD-DB", "GL-ES", "GSW-FR", "GU-IN", "HE-IL", "HI-IN", "HR-BA", "HR-HR", "HSB-DE", "HU-HU",
			"HY-AM", "ID-ID", "IG-NG", "II-CN", "IS-IS", "IT-CH", "IT-IT", "JA-JP", "KA-GE", "KK-KZ", "KL-GL",
			"KM-KH", "KN-IN", "KOK-IN", "KO-KR", "KY-KG", "LB-LU", "LO-LA", "LT-LT", "LV-LV", "MI-NZ", "MK-MK",
			"ML-IN", "MN-MN", "MOH-CA", "MR-IN", "MS-BN", "MS-MY", "MT-MT", "NB-NO", "NE-NP", "NL-BE", "NL-NL",
			"NN-NO", "NSO-ZA", "OC-FR", "OR-IN", "PA-IN", "PL-PL", "PRS-AF", "PS-AF", "PT-BR", "PT-PT", "QUT-GT",
			"QUZ-BO", "QUZ-EC", "QUZ-PE", "RM-CH", "RO-RO", "RU-RU", "RW-RW", "SAH-RU", "SA-IN", "SE-FI", "SE-NO",
			"SE-SE", "SI-LK", "SK-SK", "SL-SI", "SMA-NO", "SMA-SE", "SMJ-NO", "SMJ-SE", "SMN-FI", "SMS-FI", "SQ-AL",
			"SV-FI", "SV-SE", "SW-KE", "SYR-SY", "TA-IN", "TE-IN", "TH-TH", "TK-TM", "TN-ZA", "TR-TR", "TT-RU",
			"UG-CN", "UK-UA", "UR-PK", "VI-VN", "WO-SN", "XH-ZA", "YO-NG", "ZH-CN", "ZH-HK", "ZH-MO", "ZH-SG",
			"ZH-TW", "ZU-ZA", "AZ-CYRL-AZ", "AZ-LATN-AZ", "BS-CYRL-BA", "BS-LATN-BA", "HA-LATN-NG", "IU-CANS-CA",
			"IU-LATN-CA", "MN-MONG-CN", "SR-CYRL-BA", "SR-CYRL-CS", "SR-CYRL-ME", "SR-CYRL-RS", "SR-LATN-BA",
			"SR-LATN-CS", "SR-LATN-ME", "SR-LATN-RS", "TG-CYRL-TJ", "TZM-LATN-DZ", "UZ-CYRL-UZ", "UZ-LATN-UZ",
		};

		// SAP Business Objects programs are not normalized
		private static readonly Regex _sapPackage = new($@"^(?:[{Upper.Trim('[', ']')}\p{{Nd}}]+[\._])+[{Upper.Trim('[', ']')}\p{{Nd}}]+(?:-(?:\p{{Nd}}+\.)+\p{{Nd}}+)(?:-(?:{Upper}{{2}}(?:_{Upper}{{2}})?|CORE))(?:-(?:{Upper}{{2}}|\p{{Nd}}{{2}}))$", Options);

		// KB numbers are extracted from their parentheses and preserved
		private static readonly Regex _kbNumbers = new(@"\((KB\d+)\)", Options);

		// The program name regexes of WinGet, applied in this order until nothing changes anymore
		private static readonly Regex[] _programNameRegexes =
		[
			// Roblox programs
			new(@"(?<=^ROBLOX\s(PLAYER|STUDIO))(\sFOR\s.*)", Options),
			// Bomgar programs
			new(@"(?<=^BOMGAR\s(JUMP CLIENT|(ACCESS|REPRESENTATIVE) CONSOLE|BUTTON)|^EMBEDDED CALLBACK)(\s.*)", Options),
			// Text in parentheses at the front
			new(@"^\(.*?\)", Options),
			// Empty parentheses, brackets and quotes
			new(@"(\(\s*\)|\[\s*\]|""\s*"")", Options),
			// File paths in some Green Hills Software program names
			new(@"\(CHANGE #\d{1,2} TO [CDEF]:\\(.+?\\)*[^\s]*\\?\)", Options),
			// File paths in parentheses
			new(@"\([CDEF]:\\(.+?\\)*[^\s]*\\?\)", Options),
			// File paths in quotes
			new(@"""[CDEF]:\\(.+?\\)*[^\s]*\\?""", Options),
			// File paths
			new(@"((INSTALLED\sAT|IN)\s)?[CDEF]:\\(.+?\\)*[^\s]*\\?", Options),
			// Versions with a letter prefix, e.g. 'R2021.1'
			new($@"(?<!\p{{L}})(?:(?:V|VER|VERSI(?:O|Ó)N|VERSÃO|VERSIE|WERSJA|BUILD|RELEASE|RC|SP)\P{{L}})?{Upper}\p{{Nd}}+(?:[\p{{Po}}\p{{Pd}}\p{{Pc}}]\p{{Nd}}+)+", Options),
			_versionDelimited,
			_version,
			// EN (English) at the end
			new(@"\sEN\s*$", Options),
			_nonNestedBracket,
			_bracketEnclosed,
			_uriProtocol,
			// Symbols at the beginning
			new(@"^[^\p{L}\p{Nd}]+", Options),
			// Symbols at the end
			new(@"[^\p{L}\p{Nd}]+$", Options),
		];

		private static readonly Regex _programNameSplit = new(@"[^\p{L}\p{Nd}\+\&]", Options);

		#endregion

		#region Publisher expressions

		// The publisher regexes of WinGet, applied in this order until nothing changes anymore
		private static readonly Regex[] _publisherRegexes =
		[
			_versionDelimited,
			_version,
			_nonNestedBracket,
			_bracketEnclosed,
			_uriProtocol,
			// Words without any letter
			new(@"(?<=^|\s)[^\p{L}]+(?=\s|$)", Options),
			// Non-letters at the end
			new(@"\P{L}+$", Options),
			// Separators of acronyms, e.g. 'I.B.M.'
			new(@"(?:(?<=^\p{L})|(?<=\P{L}\p{L}))(\.|\/)(?=\p{L}(?:\P{L}|$))", Options),
		];

		private static readonly Regex _publisherSplit = new(@"[^\p{L}\p{Nd}]", Options);

		#endregion

		/// <summary>
		/// Normalizes an application name like WinGet, e.g. 'Nextcloud Talk (Machine)' => 'nextcloudtalk', 'Podman Desktop 1.31.0' => 'podmandesktop'.
		/// Architectures, locales, versions, bracketed text and legal entity suffixes are removed.
		/// </summary>
		/// <param name="name">The application name to normalize.</param>
		/// <returns>The lower case letters and digits of the relevant words, or an empty string.</returns>
		public static string NormalizeName(string? name)
		{
			var words = SplitName(name, out var sapName);
			return sapName is not null ? sapName.ToLower(CultureInfo.InvariantCulture) : Finish(words);
		}

		/// <summary>
		/// Gets the relevant words of an application name in lower case, e.g. 'Podman Desktop 1.31.0' => 'podman', 'desktop'.
		/// Corresponds to the WinGet normalization that preserves white space, which WinGet uses to score new applications.
		/// </summary>
		/// <param name="name">The application name to normalize.</param>
		public static string[] GetNameWords(string? name)
		{
			var words = SplitName(name, out var sapName);
			return FinishWords(sapName is not null ? _nonLettersAndDigits.Split(sapName) : words);
		}

		private static List<string> SplitName(string? name, out string? sapName)
		{
			sapName = null;
			var words = new List<string>();
			var value = PrepareForValidation(name);
			if (value.Length == 0)
			{
				return words;
			}

			// SAP Business Objects programs keep their name
			if (_sapPackage.IsMatch(value))
			{
				sapName = value;
				return words;
			}

			foreach (var architecture in _architectures)
			{
				var replaced = architecture.Replace(value, string.Empty);
				if (!string.Equals(replaced, value, StringComparison.Ordinal))
				{
					value = replaced;
					break;
				}
			}

			value = _locale.Replace(value, match => _locales.Contains(match.Value) ? string.Empty : match.Value);
			value = _kbNumbers.Replace(value, "$1");
			value = RemoveRepeatedly(_programNameRegexes, value);

			// Legal entity suffixes are skipped, except for the first word
			foreach (var word in _programNameSplit.Split(value))
			{
				if (string.IsNullOrWhiteSpace(word) || (words.Count > 0 && _legalEntitySuffixes.Contains(word)))
				{
					continue;
				}
				words.Add(word);
			}

			return words;
		}

		/// <summary>
		/// Normalizes a publisher name like WinGet, e.g. 'Microsoft Corporation' => 'microsoft', 'Red Hat, Inc.' => 'redhat'.
		/// </summary>
		/// <param name="publisher">The publisher name to normalize.</param>
		/// <returns>The lower case letters and digits of the relevant words, or an empty string.</returns>
		public static string NormalizePublisher(string? publisher)
		{
			return Finish(SplitPublisher(publisher));
		}

		/// <summary>
		/// Gets the relevant words of a publisher name in lower case, e.g. 'Red Hat, Inc.' => 'red', 'hat'.
		/// </summary>
		/// <param name="publisher">The publisher name to normalize.</param>
		public static string[] GetPublisherWords(string? publisher)
		{
			return FinishWords(SplitPublisher(publisher));
		}

		private static List<string> SplitPublisher(string? publisher)
		{
			var words = new List<string>();
			var value = PrepareForValidation(publisher);
			if (value.Length == 0)
			{
				return words;
			}

			value = RemoveRepeatedly(_publisherRegexes, value);

			// Stop at the first legal entity suffix, except for the first word
			foreach (var word in _publisherSplit.Split(value))
			{
				if (string.IsNullOrWhiteSpace(word))
				{
					continue;
				}
				if (words.Count > 0 && _legalEntitySuffixes.Contains(word))
				{
					break;
				}
				words.Add(word);
			}

			return words;
		}

		/// <summary>
		/// Tests whether two publisher names are equal after the WinGet normalization.
		/// Like WinGet, an empty publisher only matches an empty publisher.
		/// </summary>
		public static bool IsSamePublisher(string? publisher, string? otherPublisher)
		{
			return string.Equals(NormalizePublisher(publisher), NormalizePublisher(otherPublisher), StringComparison.Ordinal);
		}

		private static string PrepareForValidation(string? value)
		{
			if (string.IsNullOrWhiteSpace(value))
			{
				return string.Empty;
			}

			var result = value!.Normalize(NormalizationForm.FormKC).Trim();
			var atPos = result.Length > 3 ? result.IndexOf("@@", 3, StringComparison.Ordinal) : -1;
			if (atPos >= 0)
			{
				result = result.Substring(0, atPos);
			}

			// Remove wrapping quotes and parentheses
			while (result.Length >= 2 &&
				((result[0] == '"' && result[result.Length - 1] == '"') || (result[0] == '(' && result[result.Length - 1] == ')')))
			{
				result = result.Substring(1, result.Length - 2);
			}

			return result;
		}

		private static string RemoveRepeatedly(Regex[] regexes, string value)
		{
			bool changed;
			do
			{
				changed = false;
				foreach (var regex in regexes)
				{
					var replaced = regex.Replace(value, string.Empty);
					changed |= !string.Equals(replaced, value, StringComparison.Ordinal);
					value = replaced;
				}
			}
			while (changed);

			return value;
		}

		private static string[] FinishWords(IEnumerable<string> words)
		{
			return words
				.Select(word => _nonLettersAndDigits.Replace(word, string.Empty).ToLower(CultureInfo.InvariantCulture))
				.Where(word => word.Length > 0)
				.ToArray();
		}

		private static string Finish(List<string> words)
		{
			return _nonLettersAndDigits.Replace(string.Concat(words), string.Empty).ToLower(CultureInfo.InvariantCulture);
		}
	}
}
