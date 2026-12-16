using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Threading;
using Microsoft.Dism.Commands;
using Microsoft.Win32;
using PSADT.ProcessManagement;
using PSADT.Types;
using PSADTNXT.Application;
using PSADTNXT.Deployment;
using PSADTNXT.Package;
using PSADTNXT.Shell;

namespace PSADTNXT.Extensions
{
	public static class NxtPsadtExtensions
	{
		private const string UPGRADE_CODE_REGISTRY = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UpgradeCodes";

		private const string PROVISIONED_PACKAGE_SUBKEY = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Applications";

		/// <summary>
		/// The name of the registry value that marks an uninstall key as hidden by a package.
		/// </summary>
		public const string HIDDEN_BY_PACKAGE_VALUE = "neoHiddenByPackage";

		private static readonly ReadOnlyDictionary<string, object?> _emptyRawValues = new(new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase));

		/// <summary>
		/// Values derived from an <see cref="InstalledApplication"/>, cached per instance. Keys are compared by reference and entries are removed when their instance is garbage collected.
		/// </summary>
		private static readonly ConditionalWeakTable<InstalledApplication, InstalledApplicationCache> _instanceCache = new();

		/// <summary>
		/// Converts a <see cref="RegistryKey"/> to an <see cref="InstalledApplication"/> object.
		/// </summary>
		/// <param name="key">The uninstall registry key to convert. Must be a root key of an uninstall key.</param>
		/// <returns>An <see cref="InstalledApplication"/> object representing the uninstall key.</returns>
		/// <exception cref="ArgumentException"/>
		public static InstalledApplication ToInstalledApplication(this RegistryKey key)
		{
			if (!key.Name.Contains(@"\Microsoft\Windows\CurrentVersion\Uninstall\"))
			{
				throw new ArgumentException("Key path is not root of uninstall keys.");
			}

			if (key.GetValue("DisplayName") is not string displayName || string.IsNullOrWhiteSpace(displayName))
			{
				throw new ArgumentException("Key does not contain a DisplayName value.");
			}

			var keyPath = key.ToPSProviderPath();
			var separatorIndex = keyPath.LastIndexOf('\\');
			var keyName = keyPath.Substring(separatorIndex + 1);
			var keyParent = keyPath.Substring(0, separatorIndex);
			var uninstallString = (string?)key.GetValue("UninstallString");
			var quietUninstallString = (string?)key.GetValue("QuietUninstallString");
			var windowsInstaller =
				(key.GetValue("WindowsInstaller") is int windowsInstallerKeyValue && windowsInstallerKeyValue != 0) ||
				uninstallString?.IndexOf("msiexec", StringComparison.OrdinalIgnoreCase) >= 0 ||
				quietUninstallString?.IndexOf("msiexec", StringComparison.OrdinalIgnoreCase) >= 0;

			DirectoryInfo? installSource = null;
			try
			{
				if (key.GetValue("InstallSource") is string installSourceValue && !string.IsNullOrWhiteSpace(installSourceValue))
				{
					installSource = new DirectoryInfo(installSourceValue.Trim('"'));
				}
			}
			catch
			{
			}

			DirectoryInfo? installLocation = null;
			try
			{
				if (key.GetValue("InstallLocation") is string installLocationValue && !string.IsNullOrWhiteSpace(installLocationValue))
				{
					installLocation = new DirectoryInfo(installLocationValue.Trim('"'));
				}
			}
			catch
			{
			}

			Uri? helpLink = null;
			try
			{
				if (key.GetValue("HelpLink") is string helpLinkValue && !string.IsNullOrWhiteSpace(helpLinkValue))
				{
					helpLink = new Uri(helpLinkValue.Trim('"'));
				}
			}
			catch
			{
			}

			return new InstalledApplication(
				keyPath,
				keyParent,
				keyName,
				windowsInstaller ? GetMsiProductCode(keyName, quietUninstallString, uninstallString) : null,
				displayName,
				(string?)key.GetValue("DisplayVersion"),
				uninstallString,
				quietUninstallString,
				installSource,
				installLocation,
				key.GetValue("InstallDate") is string installDate && DateTime.TryParseExact(installDate, "yyyyMMdd", null, DateTimeStyles.None, out var parsedInstallDate) ? parsedInstallDate : null,
				(string?)key.GetValue("Publisher"),
				helpLink,
				key.GetValue("EstimatedSize") is int size ? (uint)size : null,
				key.GetValue("SystemComponent")?.ToString() == "1",
				windowsInstaller,
				key.View != RegistryView.Registry32 && Environment.Is64BitOperatingSystem
			);
		}

		/// <summary>
		/// Gets the product code from the key name, if it is a GUID, or else the first GUID argument of the uninstall strings (best effort),
		/// e.g. for entries like <c>{GUID}.msq</c> with <c>MsiExec.exe /X {GUID}</c>.
		/// </summary>
		private static Guid? GetMsiProductCode(string? keyName, params string?[] commandLines)
		{
			if (Guid.TryParse(keyName, out var productCode))
			{
				return productCode;
			}

			foreach (var commandLine in commandLines)
			{
				if (commandLine is null || string.IsNullOrWhiteSpace(commandLine))
				{
					continue;
				}

				foreach (var argument in CommandLineUtilities.CommandLineToArgumentList(commandLine))
				{
					// The product code is a separate argument ('/X {GUID}') or attached to a switch ('/X{GUID}')
					var start = argument.Length > 0 && (argument[0] == '/' || argument[0] == '-') ? argument.IndexOf('{') : 0;
					if (start >= 0 && Guid.TryParse(argument.Substring(start), out productCode))
					{
						return productCode;
					}
				}
			}

			return null;
		}

		/// <summary>
		/// Converts a <see cref="AppxPackageObject"/> to an <see cref="InstalledApplication"/> object.
		/// </summary>
		/// <param name="package">The provisioned package object to convert.</param>
		/// <returns>An <see cref="InstalledApplication"/> object representing the package object.</returns>
		/// <exception cref="ArgumentException"/>
		public static InstalledApplication ToInstalledApplication(AppxPackageObject package)
		{
			if (package is null)
			{
				throw new ArgumentNullException(nameof(package));
			}

			var keyParent = $"Microsoft.PowerShell.Core\\Registry::HKEY_LOCAL_MACHINE\\{PROVISIONED_PACKAGE_SUBKEY}";
			var keyPath = $"{keyParent}\\{package.PackageName}";
			var powershellPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
			var manifestPath = Environment.ExpandEnvironmentVariables(package.InstallLocation);
			var rootDir = new DirectoryInfo(
				manifestPath.EndsWith("AppxBundleManifest.xml", StringComparison.OrdinalIgnoreCase)
					? Path.GetDirectoryName(Path.GetDirectoryName(manifestPath))!
					: Path.GetDirectoryName(manifestPath)!
			);

			return new InstalledApplication(
				keyPath,
				keyParent,
				package.PackageName,
				null,
				package.DisplayName,
				$"{package.MajorVersion}.{package.MinorVersion}.{package.Build}.{package.Revision}",
				$"{powershellPath} -Wi Hi -NoP -NonI -C \"Remove-AppxProvisionedPackage -Online -AllUsers -PackageName '{package.PackageName}' -ErrorAction Stop\"",
				null,
				null,
				rootDir,
				null,
				package.PublisherId,
				null,
				GetEstimatedSize(rootDir),
				false,
				false,
				package.Architecture is 9 or 11 or 12
			);
		}

		public static bool IsInnoSetupInstaller(this InstalledApplication application)
		{
			if (application is null)
			{
				throw new ArgumentNullException(nameof(application));
			}

			return application.IsArp() && application.PSChildName.EndsWith("_is1");
		}

		/// <summary>
		/// Gets whether the application is a WiX Burn bundle.
		/// Burn writes BundleCachePath and EngineVersion together with the DisplayName in WiX 3.8+ and 4+, so every visible bundle key carries both.
		/// The BundleProviderKey is not used, because it is optional and may differ from the key name (e.g. Visual C++ Redistributable).
		/// </summary>
		public static bool IsBurnInstaller(this InstalledApplication application)
		{
			if (application is null)
			{
				throw new ArgumentNullException(nameof(application));
			}

			return GetOrAddCachedValue(ref application.GetCache().BurnInstaller, application, static app =>
			{
				using var key = OpenKey(app);
				return key?.GetValue("BundleCachePath") is not null && key.GetValue("EngineVersion") is not null;
			});
		}

		/// <summary>
		/// Gets whether the application was installed by a Nullsoft (NSIS) installer.
		/// NSIS leaves no reliable trace in the uninstall key, so the uninstaller is identified by the ".ndata" section of the NSIS stub.
		/// Non-ARP entries, MSI and Inno Setup are rejected without file access. The result of the file check is cached for the lifetime of the <paramref name="application"/> instance.
		/// </summary>
		public static bool IsNullsoftInstaller(this InstalledApplication application)
		{
			if (application is null)
			{
				throw new ArgumentNullException(nameof(application));
			}

			return !application.WindowsInstaller && application.IsArp() && !application.IsInnoSetupInstaller() &&
				GetOrAddCachedValue(ref application.GetCache().NullsoftInstaller, application, HasNullsoftUninstaller);
		}

		/// <summary>
		/// Checks whether the uninstaller of the application is an NSIS executable.
		/// </summary>
		/// <returns><see langword="false"/> if the uninstall string does not start with an absolute path to an existing executable or the file cannot be read.</returns>
		/// <remarks>
		/// PSADT keeps the file path of the uninstall string as written, so environment variables are expanded here.
		/// <see cref="object.ToString"/> returns that original path, whereas <see cref="FileSystemInfo.FullName"/> would resolve a relative path against the current directory.
		/// </remarks>
		private static bool HasNullsoftUninstaller(InstalledApplication application)
		{
			var filePath = application.UninstallStringFilePath ?? application.QuietUninstallStringFilePath;
			if (filePath is null)
			{
				return false;
			}

			try
			{
				var uninstaller = Environment.ExpandEnvironmentVariables(filePath.ToString());
				if (!uninstaller.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || !Path.IsPathRooted(uninstaller))
				{
					return false;
				}

				var file = new FileInfo(uninstaller);
				return file.Exists && file.GetPortableExecutableSectionNames().Contains(".ndata");
			}
			catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.Security.SecurityException or ArgumentException or NotSupportedException)
			{
				return false;
			}
		}

		/// <summary>
		/// Gets the deployment method matching the installer technology of the application.
		/// The Nullsoft check is last, because it may have to read the uninstaller file.
		/// </summary>
		/// <returns>The deployment method, or <see langword="null"/> if the installer technology cannot be identified.</returns>
		public static DeploymentMethod? GetDeploymentMethod(this InstalledApplication application)
		{
			if (application is null)
			{
				throw new ArgumentNullException(nameof(application));
			}

			return application.WindowsInstaller ? DeploymentMethod.MSI
				: application.GetApplicationStore() == ApplicationStore.AppX ? DeploymentMethod.AppX
				: application.IsBurnInstaller() ? DeploymentMethod.Burn
				: application.IsInnoSetupInstaller() ? DeploymentMethod.InnoSetup
				: application.IsNullsoftInstaller() ? DeploymentMethod.Nullsoft
				: null;
		}

		/// <summary>
		/// Gets all values of the uninstall registry key the application was read from.
		/// The values are read from the registry on every call.
		/// </summary>
		/// <param name="application">The application to read the values for.</param>
		/// <returns>A read-only, case-insensitive dictionary of value names and data. Empty for non-ARP entries or if the key does not exist.</returns>
		public static ReadOnlyDictionary<string, object?> GetRawValues(this InstalledApplication application)
		{
			using var key = OpenKey(application);
			return key?.GetValues() ?? _emptyRawValues;
		}

		/// <summary>
		/// Gets a single value of the uninstall registry key the application was read from.
		/// </summary>
		/// <param name="application">The application to read the value for.</param>
		/// <param name="name">The name of the registry value. Case-insensitive.</param>
		/// <param name="defaultValue">The value returned if the registry value does not exist.</param>
		/// <returns>The registry value data or <paramref name="defaultValue"/>.</returns>
		public static object? GetRawValue(this InstalledApplication application, string name, object? defaultValue = null)
		{
			using var key = OpenKey(application);
			return key is null ? defaultValue : key.GetValue(name, defaultValue);
		}

		/// <summary>
		/// Tries to get a single value of the uninstall registry key the application was read from as <typeparamref name="T"/>.
		/// </summary>
		/// <typeparam name="T">The expected type of the registry value data.</typeparam>
		/// <param name="application">The application to read the value for.</param>
		/// <param name="name">The name of the registry value. Case-insensitive.</param>
		/// <param name="value">The registry value data if found and of type <typeparamref name="T"/>.</param>
		/// <returns><see langword="true"/> if the value exists and is of type <typeparamref name="T"/>, otherwise <see langword="false"/>.</returns>
		public static bool TryGetRawValue<T>(this InstalledApplication application, string name, out T value)
		{
			if (application.GetRawValue(name) is T typedValue)
			{
				value = typedValue;
				return true;
			}

			value = default!;
			return false;
		}

		public static void Hide(this InstalledApplication application)
		{
			application.Hide(null);
		}

		/// <summary>
		/// Hides the application by setting SystemComponent and marks the key as hidden by a package.
		/// </summary>
		/// <param name="application">The application to hide.</param>
		/// <param name="packageReference">The registry key reference of the package hiding the application. Defaults to "1".</param>
		public static void Hide(this InstalledApplication application, string? packageReference)
		{
			if (!application.IsArp())
			{
				return;
			}
			using var key = NxtPowerShell.ToRegistryKeyFromPSProviderPath(application.PSPath, true);
			key?.SetValue("SystemComponent", 1, RegistryValueKind.DWord);
			key?.SetValue(HIDDEN_BY_PACKAGE_VALUE, string.IsNullOrWhiteSpace(packageReference) ? "1" : packageReference, RegistryValueKind.String);
		}

		public static void Unhide(this InstalledApplication application)
		{
			if (!application.IsArp())
			{
				return;
			}
			using var key = NxtPowerShell.ToRegistryKeyFromPSProviderPath(application.PSPath, true);
			key?.DeleteValue("SystemComponent", false);
			key?.DeleteValue(HIDDEN_BY_PACKAGE_VALUE, false);
		}

		/// <summary>
		/// Gets whether the application was hidden by a package, i.e. the uninstall key carries the <see cref="HIDDEN_BY_PACKAGE_VALUE"/> marker.
		/// </summary>
		public static bool IsHiddenByPackage(this InstalledApplication application)
		{
			if (application is null)
			{
				throw new ArgumentNullException(nameof(application));
			}

			return application.GetRawValue(HIDDEN_BY_PACKAGE_VALUE) is not null;
		}

		/// <summary>
		/// Opens the uninstall registry key the application was read from as read-only.
		/// </summary>
		/// <returns>The opened key, or <see langword="null"/> for non-ARP entries or if the key does not exist. The caller must dispose it.</returns>
		private static RegistryKey? OpenKey(this InstalledApplication application)
		{
			if (application is null)
			{
				throw new ArgumentNullException(nameof(application));
			}

			return application.IsArp() ? application.PSPath.ToRegistryKeyFromPSProviderPath() : null;
		}

		/// <summary>
		/// Gets the store the application was read from. The result is cached for the lifetime of the <paramref name="application"/> instance.
		/// </summary>
		public static ApplicationStore GetApplicationStore(this InstalledApplication application)
		{
			return GetOrAddCachedValue(ref application.GetCache().Store, application, ResolveApplicationStore);
		}

		private static ApplicationStore ResolveApplicationStore(InstalledApplication application)
		{
#pragma warning disable CA2249 // Use of string.IndexOf is required for net framework
			if (application.PSParentPath.IndexOf(PROVISIONED_PACKAGE_SUBKEY, StringComparison.OrdinalIgnoreCase) >= 0)
			{
				return ApplicationStore.AppX;
			}
#pragma warning restore CA2249
			if (NxtRegisteredPackage.IsPackageEntry(application))
			{
				return ApplicationStore.Package;
			}

			// Default to ARP store
			return application.Is64BitApplication ? ApplicationStore.ARP64 : ApplicationStore.ARP32;
		}

		/// <summary>
		/// Gets the upgrade code of a Windows Installer application. The result is cached for the lifetime of the <paramref name="application"/> instance.
		/// </summary>
		/// <returns>The upgrade code, or <see langword="null"/> if the application is no Windows Installer application or has no upgrade code.</returns>
		[Obsolete("Implemented in 4.2.0")]
		public static Guid? GetUpgradeCode(this InstalledApplication application)
		{
			return GetOrAddCachedValue(ref application.GetCache().UpgradeCode, application, static app =>
				app.WindowsInstaller && app.ProductCode is Guid productCode ? GetUpgradeCode(productCode) : null
			);
		}

		[Obsolete("Implemented in 4.2.0")]
		public static Guid? GetUpgradeCode(Guid productCode)
		{
			var packedProductCode = CompressGuid(productCode);

			using var baseKey = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64);
			using var upgradeCodeBaseKey = baseKey.OpenSubKey(UPGRADE_CODE_REGISTRY);
			if (upgradeCodeBaseKey == null)
			{
				return null;
			}

			foreach (var packedUpgradeCode in upgradeCodeBaseKey.GetSubKeyNames())
			{
				using var upgradeCodeKey = upgradeCodeBaseKey.OpenSubKey(packedUpgradeCode);
				if (upgradeCodeKey?.GetValue(packedProductCode) != null && TryDecompressGuid(packedUpgradeCode, out var upgradeCode))
				{
					return upgradeCode;
				}
			}

			return null;
		}

		/// <summary>
		/// Converts a <see cref="Guid"/> into the packed form Windows Installer uses as registry key and value names.
		/// </summary>
		/// <param name="unpacked">The guid to pack.</param>
		/// <returns>32 uppercase hexadecimal characters, each byte of the guid written low nibble first.</returns>
		[Obsolete("Implemented in 4.2.0")]
		private static string CompressGuid(Guid unpacked)
		{
			static char ToHexUpper(int nibble)
			{
				return (char)(nibble < 10 ? '0' + nibble : 'A' + (nibble - 10));
			}

			var bytes = unpacked.ToByteArray();
			var packed = new char[bytes.Length * 2];
			for (var i = 0; i < bytes.Length; i++)
			{
				packed[i * 2] = ToHexUpper(bytes[i] & 0x0F);
				packed[(i * 2) + 1] = ToHexUpper(bytes[i] >> 4);
			}

			return new string(packed);
		}

		/// <summary>
		/// Converts a packed Windows Installer guid back into a <see cref="Guid"/>.
		/// </summary>
		/// <param name="packed">The packed guid, as produced by <see cref="CompressGuid"/>.</param>
		/// <param name="unpacked">The decoded guid, or <see cref="Guid.Empty"/> if the input is not a packed guid.</param>
		/// <returns><see langword="true"/> if the input was a packed guid, otherwise <see langword="false"/>.</returns>
		[Obsolete("Implemented in 4.2.0")]
		private static bool TryDecompressGuid(string packed, out Guid unpacked)
		{
			static int FromHexNibble(char c)
			{
				return c is >= '0' and <= '9' ? c - '0' : c is >= 'A' and <= 'F' ? c - 'A' + 10 : c is >= 'a' and <= 'f' ? c - 'a' + 10 : -1;
			}

			unpacked = Guid.Empty;
			var bytes = new byte[16];
			if (packed.Length != bytes.Length * 2)
			{
				return false;
			}

			for (var i = 0; i < bytes.Length; i++)
			{
				var low = FromHexNibble(packed[i * 2]);
				var high = FromHexNibble(packed[(i * 2) + 1]);
				if (low < 0 || high < 0)
				{
					return false;
				}

				bytes[i] = (byte)((high << 4) | low);
			}

			unpacked = new Guid(bytes);
			return true;
		}

		/// <summary>
		/// Gets the size of a directory in KB like the EstimatedSize of an uninstall entry. Returns 0 if the size cannot be determined.
		/// </summary>
		private static uint GetEstimatedSize(DirectoryInfo directory)
		{
			try
			{
				return (uint)Math.Min(directory.GetSize() / 1024, uint.MaxValue);
			}
			catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.Security.SecurityException)
			{
				return 0;
			}
		}

		private static bool IsArp(this InstalledApplication application)
		{
			return application.PSParentPath.EndsWith(@"\Microsoft\Windows\CurrentVersion\Uninstall", StringComparison.OrdinalIgnoreCase);
		}

		/// <summary>
		/// Gets the cache of the application instance, creating it on first access.
		/// </summary>
		private static InstalledApplicationCache GetCache(this InstalledApplication application)
		{
			return _instanceCache.GetOrCreateValue(application ?? throw new ArgumentNullException(nameof(application)));
		}

		/// <summary>
		/// Gets the value of a cache slot, computing and storing it on first access.
		/// Concurrent first accesses may compute the value more than once, but always store a complete value.
		/// </summary>
		/// <param name="slot">The field of the <see cref="InstalledApplicationCache"/> that holds the value.</param>
		/// <param name="application">The application to compute the value for.</param>
		/// <param name="factory">Computes the value.</param>
		private static T GetOrAddCachedValue<T>(ref CachedValue<T>? slot, InstalledApplication application, Func<InstalledApplication, T> factory)
		{
			var cached = Volatile.Read(ref slot);
			if (cached is null)
			{
				cached = new CachedValue<T>(factory(application));
				Volatile.Write(ref slot, cached);
			}

			return cached.Value;
		}

		/// <summary>
		/// Values derived from one <see cref="InstalledApplication"/> instance. Each field is a slot for <see cref="GetOrAddCachedValue"/> and is <see langword="null"/> until first computed.
		/// Only cache values that cannot change during the lifetime of an instance.
		/// </summary>
		private sealed class InstalledApplicationCache
		{
			public CachedValue<bool>? BurnInstaller;

			public CachedValue<bool>? NullsoftInstaller;

			public CachedValue<ApplicationStore>? Store;

			public CachedValue<Guid?>? UpgradeCode;
		}

		/// <summary>
		/// An immutable computed value. A reference type, so a slot can be published atomically and <see langword="null"/> means "not computed yet", even if the value itself is <see langword="null"/>.
		/// </summary>
		private sealed class CachedValue<T>(T value)
		{
			public T Value { get; } = value;
		}
	}
}
