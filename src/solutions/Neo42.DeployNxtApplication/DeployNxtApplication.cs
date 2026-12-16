using System;
using System.Collections.Generic;
using System.Collections;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Windows.Forms;
using Microsoft.PowerShell;
using System.Management.Automation.Language;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

namespace Neo42.DeployNxtApplication
{
	public static class DeployNxtApplication
	{
		private static readonly string _deployScript = Path.Combine(Path.GetDirectoryName(Application.ExecutablePath), "Deploy-Application.ps1");

		private static readonly string _deployDirectory = Path.GetDirectoryName(Application.ExecutablePath);

		private static readonly char[] _stringMarker = ['\'', '"'];

		private static readonly List<string> _deployScriptArguments = [.. Environment.GetCommandLineArgs().Skip(1)];

		private static readonly string _deploymentType = GetPowershellArgumentValue(_deployScriptArguments, "DeploymentType", 0) ?? "Install";

		private static readonly bool _asAdmin = !_deploymentType.EndsWith("UserPart", StringComparison.OrdinalIgnoreCase);

		private static readonly bool _isTrigger = _deploymentType.StartsWith("Trigger", StringComparison.OrdinalIgnoreCase);

		private const int ERROR_EXIT_CODE = 60010;

		private static ExecutionPolicy _executionPolicy = ExecutionPolicy.Default;

		public static void Main()
		{
			try
			{
				if (!File.Exists(_deployScript))
				{
					throw new FileNotFoundException($"The deployment script '{_deployScript}' does not exist.");
				}

				var powerShellPath = FindPowerShellPath();

				LoadSettings();

				if (_isTrigger)
				{
					var deploymentTypeIndex = GetPowershellArgumentValueIndex(_deployScriptArguments, "DeploymentType", 0);
					_deployScriptArguments[deploymentTypeIndex] = Regex.Replace(_deployScriptArguments[deploymentTypeIndex], @"\bTrigger", string.Empty, RegexOptions.IgnoreCase);
				}

				Environment.Exit(
					ExecutePowerShell(
						powerShellPath,
						_deployScript,
						_deployScriptArguments,
						_executionPolicy,
						_deployDirectory,
						_asAdmin,
						_isTrigger
					)
				);
			}
			catch (Exception ex)
			{
				_ = MessageBox.Show($"{ex.Message}\n\n{ex.StackTrace}", $"{Application.ProductName} {Application.ProductVersion}", MessageBoxButtons.OK, MessageBoxIcon.Error, MessageBoxDefaultButton.Button1);
			}
			finally
			{
				Environment.Exit(ERROR_EXIT_CODE);
			}
		}

		private static void LoadSettings()
		{
			var configLoadOrder = new List<string>()
			{
				Path.Combine(_deployDirectory, "PSAppDeployToolkit.Neo42.Extensions", "Config", "config.psd1"),
				Path.Combine(_deployDirectory, "Config", "config.psd1")
			};
			configLoadOrder.AddRange(Directory.EnumerateDirectories(_deployDirectory, "Overrides.*").Select(d => Path.Combine(d, "Config", "config.psd1")));
			_ = configLoadOrder.RemoveAll(f => !File.Exists(f));

			foreach (var configPath in configLoadOrder)
			{
				var config = ImportPsDataFile(configPath);
				if (config["NXT"] is not Hashtable nxtSettings)
				{
					continue;
				}

				if (nxtSettings["PowerShell"] is Hashtable powerShellSettings && powerShellSettings["ExecutionPolicy"] is string execPolicyStr && Enum.TryParse(execPolicyStr, out ExecutionPolicy execPolicy))
				{
					_executionPolicy = execPolicy;
				}
			}
		}

		[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
		private static extern uint SearchPathW(string? lpPath, string lpFileName, string? lpExtension, uint nBufferLength, StringBuilder? lpBuffer, IntPtr lpFilePart);

		/// <summary>
		/// Determines the PowerShell executable used to run the deployment script.
		/// Windows PowerShell is preferred. If it is not available, PowerShell 7 (pwsh.exe) is located via the Win32 SearchPath function.
		/// Only locations that are valid in system context are considered: the system directory and the machine PATH.
		/// The application directory, the current directory and the user PATH are never searched.
		/// </summary>
		/// <exception cref="FileNotFoundException">Neither Windows PowerShell nor PowerShell 7 could be found.</exception>
		private static string FindPowerShellPath()
		{
			// From a 32-bit process on a 64-bit OS, System32 is redirected to SysWOW64, so use Sysnative to reach the 64-bit Windows PowerShell.
			var windowsPowerShellPath = Environment.Is64BitOperatingSystem && !Environment.Is64BitProcess
				? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"Sysnative\WindowsPowerShell\v1.0\powershell.exe")
				: Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
			if (File.Exists(windowsPowerShellPath))
			{
				return windowsPowerShellPath;
			}

			return FindInMachinePath("pwsh.exe")
				?? throw new FileNotFoundException("Neither Windows PowerShell nor PowerShell Core could be found.");
		}

		/// <summary>
		/// Searches the machine PATH for a file using the Win32 SearchPath function.
		/// The process PATH is not used, as it may contain user-writable entries (user PATH, WindowsApps aliases).
		/// Passing an explicit search path also prevents SearchPath from probing the application and current directory.
		/// </summary>
		/// <param name="fileName">The name of the file to search for.</param>
		/// <returns>The full path of the first match, or <see langword="null"/> if the file was not found.</returns>
		private static string? FindInMachinePath(string fileName)
		{
			var machinePath = string.Join(
				";",
				(Environment.GetEnvironmentVariable("Path", EnvironmentVariableTarget.Machine) ?? string.Empty)
					.Split([';'], StringSplitOptions.RemoveEmptyEntries)
					.Select(static p => p.Trim().Trim('"'))
					.Where(static p => p.Length > 0 && Path.IsPathRooted(p))
			);
			if (machinePath.Length == 0)
			{
				return null;
			}

			var requiredLength = SearchPathW(machinePath, fileName, null, 0, null, IntPtr.Zero);
			if (requiredLength == 0)
			{
				return null;
			}

			var buffer = new StringBuilder((int)requiredLength);
			var length = SearchPathW(machinePath, fileName, null, (uint)buffer.Capacity, buffer, IntPtr.Zero);
			return length > 0 && length < buffer.Capacity ? buffer.ToString() : null;
		}

		private static string GetPowerShellArgumentString(string file, IEnumerable<string> args, ExecutionPolicy execPolicy)
		{
			return $"-NoP -NoL -NonI -EP {execPolicy} -C \"&{{&'{CodeGeneration.EscapeSingleQuotedStringContent(file)}' "
				+ string.Join(" ", args.Select(QuotePowerShellArgument))
				+ ";exit(@(!$?;gv LASTEXITCODE -va -ea 0)[-1])\"}";
		}

		/// <summary>
		/// Empty arguments and arguments with whitespace or quotes are passed as single-quoted literals.
		/// All other arguments are passed as typed, so parameter names and values like -Switch:$true keep working.
		/// </summary>
		private static string QuotePowerShellArgument(string arg)
		{
			return arg.Length > 0 && !arg.Any(c => char.IsWhiteSpace(c) || c is '\'' or '"')
				? arg
				: $"'{CodeGeneration.EscapeSingleQuotedStringContent(arg).Replace("\"", "\\\"")}'";
		}

		private static int ExecutePowerShell(string powerShellPath, string file, IEnumerable<string> args, ExecutionPolicy execPolicy, string workingDir, bool asAdmin, bool detached)
		{
			Environment.SetEnvironmentVariable("PSModulePath", null, EnvironmentVariableTarget.Process); // Clear the PSModulePath to avoid module loading issues.

			using var process = Process.Start(
				new ProcessStartInfo
				{
					FileName = powerShellPath,
					Arguments = GetPowerShellArgumentString(file, args, execPolicy),
					WorkingDirectory = workingDir,
					WindowStyle = ProcessWindowStyle.Hidden,
					UseShellExecute = true,
					Verb = asAdmin ? "runas" : null
				}
			);

			if (!detached)
			{
				if (!process.WaitForExit(7200000)) // Wait for up to 120 minutes
				{
					process.Kill();
					throw new TimeoutException($"The PowerShell process '{powerShellPath}' did not exit within the expected time limit.");
				}
				return process.ExitCode;
			}
			else
			{
				return 0;
			}
		}

		private static Hashtable ImportPsDataFile(string path)
		{
			var ast = Parser.ParseFile(path, out _, out var errors);
			if (errors.Length > 0)
			{
				throw new InvalidOperationException($"{string.Join(", ", errors.Select(static e => e.Message))}");
			}

			if (ast.Find(static a => a is HashtableAst, false) is not HashtableAst hashtable)
			{
				throw new InvalidOperationException($"The file '{path}' does not contain a valid hashtable.");
			}

			return (Hashtable)hashtable.SafeGetValue();
		}

		private static string? GetPowershellArgumentValue(this List<string> argumentList, string argument, uint? position = null)
		{
			var index = GetPowershellArgumentValueIndex(argumentList, argument, position);
			if (index < 0)
			{
				return null;
			}

			var argumentString = argumentList[index];

			if (argumentString.StartsWith("-" + argument + ":", StringComparison.OrdinalIgnoreCase))
			{
				argumentString = argumentString.Split([':'], 2).Last();
			}

			if (argumentString.Length >= 2
				&& argumentString.First() is char startChar
				&& argumentString.Last() == startChar
				&& _stringMarker.Contains(startChar)
			)
			{
				argumentString = argumentString.Substring(1, argumentString.Length - 2);
			}

			return argumentString;
		}

		private static int GetPowershellArgumentValueIndex(this List<string> argumentList, string argument, uint? position = null)
		{
			var index = argumentList.FindIndex(s => s.Equals("-" + argument, StringComparison.OrdinalIgnoreCase) || s.StartsWith("-" + argument + ":", StringComparison.OrdinalIgnoreCase));
			if (index >= 0)
			{
				if (argumentList[index].StartsWith("-" + argument + ":", StringComparison.OrdinalIgnoreCase))
				{
					return index;
				}

				return argumentList.Count > index + 1 && !argumentList[index + 1].StartsWith("-") ? index + 1 : -1;
			}

			if (position is not null && argumentList.Count > position && argumentList.Take((int)position + 1).All(s => !s.StartsWith("-")))
			{
				return (int)position;
			}

			return -1;
		}
	}
}
