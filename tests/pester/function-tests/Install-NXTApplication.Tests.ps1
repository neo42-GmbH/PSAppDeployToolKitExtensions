BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'Install-NXTApplication' {
	BeforeAll {
		[PSADTNXT.Foundation.NxtDeploymentSession]$adtSession = Get-ADTSession
		[PSADTNXT.Deployment.NxtInstallationInstructions]$installation = $adtSession.NXT.Install
		[PSADTNXT.Application.NxtApplicationCriteria]$criteria = $adtSession.NXT.Detection.Criteria
		[System.String]$applicationKeyPath = "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$($criteria.Identifier)"

		function Test-MockApplication {
			[Microsoft.Win32.RegistryKey]$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
			try {
				[Microsoft.Win32.RegistryKey]$applicationKey = $baseKey.OpenSubKey($applicationKeyPath)
				if ($null -eq $applicationKey) { return $false }
				$applicationKey.Dispose()
				return $true
			}
			finally {
				$baseKey.Dispose()
			}
		}

		function Remove-MockApplication {
			[Microsoft.Win32.RegistryKey]$baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
			try {
				$baseKey.DeleteSubKeyTree($applicationKeyPath, $false)
			}
			finally {
				$baseKey.Dispose()
			}
		}

		Remove-MockApplication
	}
	AfterEach {
		Remove-MockApplication
	}
	AfterAll {
		Remove-MockApplication
	}

	Context 'When using the ExitCodes parameter set' {
		It 'Should install the reference application' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList $installation.Arguments -Method $installation.Method
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should register the reference application with the expected data' {
			$null = Install-NXTApplication -Target $installation.Target -ArgumentList $installation.Arguments -Method $installation.Method
			[PSADT.Types.InstalledApplication[]]$applications = @(Get-NXTApplication -Criteria $criteria)
			$applications | Should -HaveCount 1
			$applications[0].DisplayName | Should -Be 'Pester Mock Package'
			$applications[0].DisplayVersion | Should -Be $adtSession.AppVersion
			$applications[0].WindowsInstaller | Should -BeFalse
		}

		It 'Should take the target as positional parameter' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication $installation.Target -ArgumentList $installation.Arguments
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should take the target by alias' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -FilePath $installation.Target -ArgumentList $installation.Arguments
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should validate the installation when criteria is specified' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList $installation.Arguments -Criteria $criteria
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should accept criteria as hashtable' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList $installation.Arguments -Criteria @{ Store = $criteria.Store; Identifier = $criteria.Identifier }
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should accept criteria as string' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList $installation.Arguments -Criteria $criteria.Identifier
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should accept criteria as scriptblock' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList $installation.Arguments -Criteria { $_.DisplayName -eq 'Pester Mock Package' }
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should throw when criteria is specified but the application was not installed' {
			{
				Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 0' -Criteria $criteria -ValidationTimeout 1 -ErrorAction Stop
			} | Should -Throw
		}

		It 'Should wait for an application that is registered after the installer has finished' {
			# The installer returns immediately, while the application is registered by another process about 7 seconds later
			$null = Start-Process -FilePath $installation.Target -ArgumentList ($installation.Arguments -replace '^/c ', '/c ping -n 8 127.0.0.1 >nul & ') -WindowStyle Hidden
			[System.Diagnostics.Stopwatch]$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 0' -Criteria $criteria -ErrorAction Stop
			$result.ExitCode | Should -Be 0
			$stopwatch.Elapsed.TotalSeconds | Should -BeGreaterThan 5
			$stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 30
		}

		It 'Should treat custom success exit codes as success' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 5' -SuccessExitCodes 5 -ErrorAction Stop
			$result.ExitCode | Should -Be 5
		}
	}

	Context 'When using the IgnoreExitCodes parameter set' {
		It 'Should install the reference application' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList $installation.Arguments -IgnoreExitCodes
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should return a non-success exit code without throwing' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 1' -IgnoreExitCodes -ErrorAction Stop
			$result.ExitCode | Should -Be 1
		}

		It 'Should validate the installation when criteria is specified' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList $installation.Arguments -Criteria $criteria -IgnoreExitCodes
			$result.ExitCode | Should -Be 0
			Test-MockApplication | Should -BeTrue
		}

		It 'Should throw when combined with -<Name>' -ForEach @(
			@{ Name = 'SuccessExitCodes'; Value = [System.Int32[]]@(0) }
			@{ Name = 'RebootExitCodes'; Value = [System.Int32[]]@(3010) }
			@{ Name = 'ExitOnProcessFailure'; Value = $true }
		) {
			[System.Collections.Hashtable]$exitCodeParams = @{ $Name = $Value }
			{
				Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 0' -IgnoreExitCodes @exitCodeParams -ErrorAction Stop
			} | Should -Throw
			Test-MockApplication | Should -BeFalse
		}
	}

	Context 'When composing the argument list' {
		It 'Should escape and join an argument list with multiple entries' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList '/c', 'exit', '3' -IgnoreExitCodes
			$result.ExitCode | Should -Be 3
		}

		It 'Should append the additional argument list to the argument list' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit' -AdditionalArgumentList '4' -IgnoreExitCodes
			$result.ExitCode | Should -Be 4
		}

		It 'Should escape and join an additional argument list with multiple entries' {
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $installation.Target -ArgumentList '/c' -AdditionalArgumentList 'exit', '6' -IgnoreExitCodes
			$result.ExitCode | Should -Be 6
		}
	}

	Context 'When using the Copy method' {
		BeforeAll {
			[System.String]$rootPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [System.IO.Path]::GetRandomFileName())
			[System.String]$filesPath = [System.IO.Path]::Combine($rootPath, 'Files')
			$null = [System.IO.Directory]::CreateDirectory("$filesPath\sub")
			[System.IO.File]::WriteAllText("$filesPath\tool.exe", 'tool')
			[System.IO.File]::WriteAllText("$filesPath\sub\library.dll", 'library')

			$originalDirFiles = $adtSession.DirFiles
			$adtSession.DirFiles = $filesPath
		}

		AfterAll {
			$adtSession.DirFiles = if ($originalDirFiles) { $originalDirFiles } else { [System.Management.Automation.Language.NullString]::Value }
			Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
		}

		# Copy-ADTFile would treat a missing directory with a dot in its name as a file
		It 'Should copy all files to the missing directory [<Name>]' -ForEach @(
			@{ Name = 'Tool' }
			@{ Name = 'Tool 2.1' }
			@{ Name = 'Vendor\Node.js' }
		) {
			[System.String]$target = [System.IO.Path]::Combine($rootPath, $Name)
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $target -Method Copy
			$result.ExitCode | Should -Be 0
			"$target\tool.exe" | Should -Exist
			"$target\sub\library.dll" | Should -Exist
		}

		It 'Should overwrite the files of an existing directory' {
			[System.String]$target = [System.IO.Path]::Combine($rootPath, 'Existing 1.0')
			$null = [System.IO.Directory]::CreateDirectory($target)
			[System.IO.File]::WriteAllText("$target\tool.exe", 'old')
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $target -Method Copy
			$result.ExitCode | Should -Be 0
			[System.IO.File]::ReadAllText("$target\tool.exe") | Should -Be 'tool'
		}

		It 'Should return an error code if the directory cannot be created' {
			[System.String]$target = [System.IO.Path]::Combine($rootPath, 'blocked')
			[System.IO.File]::WriteAllText($target, 'A file with the name of the directory')
			[PSADT.ProcessManagement.ProcessResult]$result = Install-NXTApplication -Target $target -Method Copy -IgnoreExitCodes
			$result.ExitCode | Should -Not -Be 0
		}
	}

	Context 'When adding the log arguments' {
		BeforeAll {
			[System.Collections.Hashtable]$deploymentConfig = (Get-ADTConfig)['NXT']['Deployment']
			[System.String]$rootPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [System.IO.Path]::GetRandomFileName())
			$null = [System.IO.Directory]::CreateDirectory($rootPath)
			[System.String]$logPath = [System.IO.Path]::Combine($adtSession.LogPath, 'Test.log')
			# An executable that writes the received arguments to a file. PowerShell 7 cannot create executables with Add-Type, so the compiler of the .NET Framework is used.
			[System.String]$recorder = "$rootPath\recorder.exe"
			[System.IO.File]::WriteAllText("$rootPath\recorder.cs", 'class P { static void Main() { string e = System.Reflection.Assembly.GetExecutingAssembly().Location, c = System.Environment.CommandLine; System.IO.File.WriteAllText(System.IO.Path.GetDirectoryName(e) + "\\arguments.txt", c.Substring(c.IndexOf("recorder.exe") + 12).TrimStart((char)34)); } }')
			$null = & "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe" -nologo "-out:$recorder" "$rootPath\recorder.cs"
			function Get-ReceivedArgument { [System.IO.File]::ReadAllText("$rootPath\arguments.txt").Trim() }
		}
		AfterAll {
			Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
		}

		It 'Should pass [<Expected>] for [<Method>]' -ForEach @(
			@{ Method = 'Burn'; Expected = '/log "<LOG>" /x' }
			@{ Method = 'InnoSetup'; Expected = '/LOG="<LOG>" /x' }
			@{ Method = 'Setup'; Expected = '/x' }
		) {
			$null = Install-NXTApplication -Target $recorder -Method $Method -ArgumentList '/x' -LogFileName 'Test.log'
			Get-ReceivedArgument | Should -BeExactly $Expected.Replace('<LOG>', $logPath)
		}

		It 'Should pass customized arguments' {
			[System.String]$original = $deploymentConfig['BitRockInstaller']['LogParams']
			try {
				$deploymentConfig['BitRockInstaller']['LogParams'] = '--debugtrace "%LogFile%"'
				$null = Install-NXTApplication -Target $recorder -Method BitRockInstaller -ArgumentList '/x' -LogFileName 'Test.log'
				Get-ReceivedArgument | Should -BeExactly "--debugtrace `"$logPath`" /x"
			}
			finally {
				$deploymentConfig['BitRockInstaller']['LogParams'] = $original
			}
		}

		It 'Should pass [<Expected>] for [<Method>] with NoLog' -ForEach @(
			@{ Method = 'Burn'; Expected = '/x' }
			@{ Method = 'InnoSetup'; Expected = '/x' }
		) {
			$null = Install-NXTApplication -Target $recorder -Method $Method -ArgumentList '/x' -NoLog
			Get-ReceivedArgument | Should -BeExactly $Expected
		}

		It 'Should not accept NoLog together with a log file name' {
			{ Install-NXTApplication -Target $recorder -LogFileName 'Test.log' -NoLog } | Should -Throw -ErrorId 'AmbiguousParameterSet*'
		}
	}

	Context 'When passing invalid parameters' {
		It 'Should throw with a <Description> target' -ForEach @(
			@{ Description = 'null'; Value = $null }
			@{ Description = 'empty'; Value = [System.String]::Empty }
		) {
			{
				Install-NXTApplication -Target $Value -ArgumentList '/c exit 0' -ErrorAction Stop
			} | Should -Throw
		}

		It 'Should throw with a null argument list' {
			{
				Install-NXTApplication -Target $installation.Target -ArgumentList $null -ErrorAction Stop
			} | Should -Throw
		}

		It 'Should throw with a null additional argument list' {
			{
				Install-NXTApplication -Target $installation.Target -AdditionalArgumentList $null -ErrorAction Stop
			} | Should -Throw
		}

		It 'Should throw with a log file name without .log extension' {
			{
				Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 0' -LogFileName 'Install.txt' -ErrorAction Stop
			} | Should -Throw
		}

		It 'Should throw with a relative cache directory' {
			{
				Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 0' -CacheDirectory 'Cache' -ErrorAction Stop
			} | Should -Throw
		}

		It 'Should throw with null criteria' {
			{
				Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 0' -Criteria $null -ErrorAction Stop
			} | Should -Throw
		}

		It 'Should throw with criteria of an invalid data type' {
			{
				Install-NXTApplication -Target $installation.Target -ArgumentList '/c exit 0' -Criteria (Get-Date) -ErrorAction Stop
			} | Should -Throw
		}
	}
}
