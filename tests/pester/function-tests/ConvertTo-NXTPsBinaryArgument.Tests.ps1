BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'ConvertTo-NXTPsBinaryArgument' {
	BeforeAll {
		[System.String]$rootPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [System.IO.Path]::GetRandomFileName())
	}

	AfterAll {
		Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
	}

	Context 'When starting a script file with the generated arguments' {
		# The package directory consists of the vendor and name of the application, so quotes may occur multiple times in the path
		It 'Should run the script in the directory [<Directory>] and pass its argument' -ForEach @(
			@{ Directory = 'Vendor\Tool'; Argument = 'Value' }
			@{ Directory = "Vendor\Sid's Tool"; Argument = "Sid's Tool" }
			@{ Directory = "Cap$([System.Char]0x2019)n Proto"; Argument = "Cap$([System.Char]0x2019)n Proto" }
			@{ Directory = "Cap$([System.Char]0x2019)n Proto\Cap$([System.Char]0x2019)n Proto"; Argument = "Cap$([System.Char]0x2019)n" }
		) {
			# Arrange - The script stores its argument next to itself and exits with a custom exit code
			[System.String]$scriptDirectory = [System.IO.Path]::Combine($rootPath, $Directory)
			[System.String]$scriptPath = [System.IO.Path]::Combine($scriptDirectory, 'script.ps1')
			$null = [System.IO.Directory]::CreateDirectory($scriptDirectory)
			[System.IO.File]::WriteAllText($scriptPath, 'param($Value) [System.IO.File]::WriteAllText("$PSScriptRoot\result.txt", $Value); exit 42')

			# Act
			[System.String]$arguments = InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions' -Parameters @{ File = $scriptPath; Value = $Argument } -ScriptBlock {
				ConvertTo-NXTPsBinaryArgument -File $File -Arguments @{ Value = $Value } -ExecutionPolicy Bypass -UseLastExitCode
			}
			[System.Diagnostics.Process]$process = Start-Process -FilePath (Get-ADTPowerShellProcessPath) -ArgumentList $arguments -WindowStyle Hidden -PassThru -Wait

			# Assert
			$process.ExitCode | Should -Be 42
			[System.IO.File]::ReadAllText([System.IO.Path]::Combine($scriptDirectory, 'result.txt')) | Should -BeExactly $Argument
		}
	}
}
