BeforeDiscovery { . "$PSScriptRoot\..\Initialize-PesterPsadtEnvironment.ps1" }

Describe 'New-NXTTemporaryFolder' {
	BeforeAll {
		# Identities
		[System.String]$sidUsers = 'S-1-5-32-545'
		[System.String]$sidAdministrators = 'S-1-5-32-544'
		[System.String]$sidSystem = 'S-1-5-18'

		# Base path of the temporary folders and the state before the tests
		[System.String]$basePath = [System.IO.Path]::Combine((Get-ADTEnvironmentTable).envSystemDrive + '\', 'n42Tmp')
		[System.String[]]$preExistingItems = @(if ([System.IO.Directory]::Exists($basePath)) { [System.IO.Directory]::GetFileSystemEntries($basePath) })
		[System.String]$skipReason = "the base path [$basePath] contains items which were not created by the tests"

		# Removes all folders created by the tests
		function Remove-TestFolder {
			if (-not [System.IO.Directory]::Exists($basePath)) { return }
			if ($preExistingItems.Count -eq 0) {
				Remove-Item -LiteralPath $basePath -Recurse -Force -ErrorAction SilentlyContinue
				return
			}
			foreach ($item in [System.IO.Directory]::GetFileSystemEntries($basePath)) {
				if ($item -notin $preExistingItems) { Remove-Item -LiteralPath $item -Recurse -Force -ErrorAction SilentlyContinue }
			}
		}

		# Returns the highest numeric folder name in the base path
		function Get-HighestFolderNumber {
			[System.UInt32]$max = 0
			[System.UInt32]$number = 0
			foreach ($directory in [System.IO.Directory]::GetDirectories($basePath)) {
				if ([System.UInt32]::TryParse([System.IO.Path]::GetFileName($directory), [ref]$number) -and $number -gt $max) { $max = $number }
			}
			return $max
		}

		# Returns the access rules of a folder as comparable strings
		function Get-AccessRuleString([System.String]$Path, [System.Boolean]$Inherited) {
			(Get-Acl -LiteralPath $Path).GetAccessRules(-not $Inherited, $Inherited, [System.Security.Principal.SecurityIdentifier]) | & {
				process { "$($_.IdentityReference.Value)|$($_.FileSystemRights)|$($_.InheritanceFlags)|$($_.AccessControlType)" }
			}
		}

		# The expected permissions of the base folder, which are inherited by the temporary folders
		[System.String[]]$expectedRules = @(
			"$sidSystem|FullControl|ContainerInherit, ObjectInherit|Allow"
			"$sidAdministrators|FullControl|ContainerInherit, ObjectInherit|Allow"
			"$sidUsers|ReadAndExecute, Synchronize|ContainerInherit, ObjectInherit|Allow"
		)
	}

	AfterAll {
		Remove-TestFolder
	}

	Context 'When creating a temporary folder' {
		AfterEach {
			Remove-TestFolder
		}

		It 'Should return the created folder' {
			$result = New-NXTTemporaryFolder
			$result | Should -BeOfType [System.IO.DirectoryInfo]
			@($result).Count | Should -Be 1
			[System.IO.Directory]::Exists($result.FullName) | Should -BeTrue
		}

		It 'Should create the folder in the base path on the system drive' {
			[System.IO.DirectoryInfo]$result = New-NXTTemporaryFolder
			$basePath | Should -BeLike "$([System.Environment]::GetEnvironmentVariable('SystemDrive'))\n42Tmp"
			$result.Parent.FullName | Should -Be ([System.IO.DirectoryInfo]::new($basePath).FullName)
		}

		It 'Should create the base path if missing' {
			if ($preExistingItems.Count -gt 0) { Set-ItResult -Skipped -Because $skipReason; return }
			Remove-TestFolder
			[System.IO.Directory]::Exists($basePath) | Should -BeFalse
			[System.IO.DirectoryInfo]$result = New-NXTTemporaryFolder
			[System.IO.Directory]::Exists($basePath) | Should -BeTrue
			$result.Name | Should -Be '1'
		}

		It 'Should name the folders with increasing numbers' {
			[System.IO.DirectoryInfo]$result1 = New-NXTTemporaryFolder
			[System.IO.DirectoryInfo]$result2 = New-NXTTemporaryFolder
			[System.UInt32]$number1 = $result1.Name
			[System.UInt32]$number2 = $result2.Name
			$number2 | Should -Be ($number1 + 1)
		}

		It 'Should use the next number after the highest existing number' {
			$null = New-NXTTemporaryFolder
			[System.UInt32]$nextNumber = (Get-HighestFolderNumber) + 10
			$null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::Combine($basePath, $nextNumber))
			(New-NXTTemporaryFolder).Name | Should -Be ($nextNumber + 1)
		}

		It 'Should ignore non-numeric folder names' {
			$null = New-NXTTemporaryFolder
			[System.UInt32]$nextNumber = (Get-HighestFolderNumber) + 1
			$null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::Combine($basePath, 'abc'))
			$null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::Combine($basePath, "$($nextNumber + 10)abc"))
			(New-NXTTemporaryFolder).Name | Should -Be $nextNumber
		}
	}

	Context 'When checking the base folder' {
		BeforeAll {
			$null = New-NXTTemporaryFolder
		}

		AfterAll {
			Remove-TestFolder
		}

		It 'Should hide the base folder' {
			[System.IO.DirectoryInfo]::new($basePath).Attributes.HasFlag([System.IO.FileAttributes]::Hidden) | Should -BeTrue
		}

		It 'Should set the administrators as owner' {
			(Get-Acl -LiteralPath $basePath).GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be $sidAdministrators
		}

		It 'Should set the predefined protected permissions' {
			(Get-Acl -LiteralPath $basePath).AreAccessRulesProtected | Should -BeTrue
			Get-AccessRuleString -Path $basePath -Inherited $false | Sort-Object | Should -Be ($expectedRules | Sort-Object)
		}

		It 'Should reset the permissions of an existing base folder' {
			[System.Security.AccessControl.DirectorySecurity]$acl = Get-Acl -LiteralPath $basePath
			$acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([System.Security.Principal.SecurityIdentifier]::new($sidUsers), 'Modify', 'ContainerInherit, ObjectInherit', 'None', 'Allow'))
			Set-Acl -LiteralPath $basePath -AclObject $acl
			$null = New-NXTTemporaryFolder
			Get-AccessRuleString -Path $basePath -Inherited $false | Sort-Object | Should -Be ($expectedRules | Sort-Object)
		}
	}

	Context 'When checking the permissions of the temporary folder' {
		BeforeAll {
			[System.IO.DirectoryInfo]$folder = New-NXTTemporaryFolder
		}

		AfterAll {
			Remove-TestFolder
		}

		It 'Should inherit the permissions of the base folder' {
			(Get-Acl -LiteralPath $folder.FullName).AreAccessRulesProtected | Should -BeFalse
			Get-AccessRuleString -Path $folder.FullName -Inherited $true | Sort-Object | Should -Be ($expectedRules | Sort-Object)
		}

		It 'Should not set explicit permissions' {
			Get-AccessRuleString -Path $folder.FullName -Inherited $false | Should -BeNullOrEmpty
		}
	}

	Context 'When removing the temporary folders' {
		AfterEach {
			Remove-TestFolder
		}

		It 'Should remove the base folder including all temporary folders' {
			if ($preExistingItems.Count -gt 0) { Set-ItResult -Skipped -Because $skipReason; return }
			$null = New-NXTTemporaryFolder
			$null = New-NXTTemporaryFolder
			InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions' -ScriptBlock { Remove-NXTTemporaryFolder }
			[System.IO.Directory]::Exists($basePath) | Should -BeFalse
		}

		It 'Should not fail if the base folder does not exist' {
			if ($preExistingItems.Count -gt 0) { Set-ItResult -Skipped -Because $skipReason; return }
			Remove-TestFolder
			{ InModuleScope -ModuleName 'PSAppDeployToolkit.Neo42.Extensions' -ScriptBlock { Remove-NXTTemporaryFolder } } | Should -Not -Throw
		}
	}

	Context 'When using invalid input' {
		It 'Should throw an error with any argument' {
			{ New-NXTTemporaryFolder -Path $basePath } | Should -Throw
			{ New-NXTTemporaryFolder $basePath } | Should -Throw
		}
	}

	Context 'When using WhatIf' {
		AfterAll {
			Remove-TestFolder
		}

		It 'Should not create a folder' {
			$null = New-NXTTemporaryFolder
			[System.Int32]$countBefore = [System.IO.Directory]::GetDirectories($basePath).Count
			# The global preference variable is used, because the -WhatIf switch fails in PSADT 4.1 for callers outside of the module
			try {
				$global:WhatIfPreference = $true
				New-NXTTemporaryFolder | Should -BeNullOrEmpty
			}
			finally {
				$global:WhatIfPreference = $false
			}
			[System.IO.Directory]::GetDirectories($basePath).Count | Should -Be $countBefore
		}
	}
}
