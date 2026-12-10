function New-NXTTemporaryFolder {
	<#
	.SYNOPSIS
	Creates and configures a new temporary folder.
	.DESCRIPTION
	This function generates a new temporary folder in a specified or default root path, ensuring the folder has specific security permissions set.
	If the provided root path doesn't exist or has incorrect permissions, it will be recreated accordingly.
	The function ensures unique naming for the temporary folder and outputs its path upon successful creation.
	Requires an active neo42 deployment session, as the temporary folders are removed when that session is closed.
	.OUTPUTS
	System.IO.DirectoryInfo - The created temporary folder.
	.EXAMPLE
	New-NxtTemporaryFolder

	Will create a new folder.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Downstream functions handle this.')]
	[CmdletBinding(SupportsShouldProcess)]
	[OutputType([System.IO.DirectoryInfo])]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
		[System.Collections.Generic.IReadOnlyDictionary[System.String, System.Object]]$adtEnvironment = Get-ADTEnvironmentTable
	}
	process {
		try {
			# The temporary folders are only cleaned up when a neo42 deployment session is closed
			if ((Get-ADTSession) -isnot [PSADTNXT.Foundation.NxtDeploymentSession]) {
				[System.Collections.Hashtable]$errorParams = @{
					Exception = [System.InvalidOperationException]::new('This function requires an active neo42 deployment session.')
					Category  = [System.Management.Automation.ErrorCategory]::InvalidOperation
					ErrorId   = 'NxtDeploymentSessionRequired'
				}
				throw (New-ADTErrorRecord @errorParams)
			}

			[System.IO.DirectoryInfo]$pathBase = [System.IO.Path]::Combine($adtEnvironment.envTemp, 'n42Tmp')
			[System.Security.Principal.SecurityIdentifier]$ownerSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
			[System.Collections.Hashtable]$newFolderSplat = @{
				Owner             = $ownerSid
				FullControl       = @($ownerSid, [System.Security.Principal.WellKnownSidType]::LocalSystemSid)
				InformationAction = [System.Management.Automation.ActionPreference]::SilentlyContinue
			}

			if (-not $pathBase.Exists) {
				Write-ADTLogEntry -Message "Base path for temporary folder [$($pathBase.FullName)] does not exist. Creating folder with predefined permissions."
				$null = New-NXTFolderWithPermission @newFolderSplat -Path $pathBase.FullName -Force
			}

			[System.UInt32]$folderNumber = $pathBase.EnumerateDirectories() | & {
				begin { [System.UInt32]$max = 0; [System.UInt32]$refStore = 0 }
				process { if ([System.UInt32]::TryParse($_.Name, [ref]$refStore) -and $refStore -gt $max) { $max = $refStore } }
				end { $max + 1 }
			}

			[System.String]$tempFolderPath = [System.IO.Path]::Combine($pathBase.FullName, $folderNumber)
			Write-ADTLogEntry -Message "Creating temporary folder [$tempFolderPath] with predefined permissions."
			New-NXTFolderWithPermission @newFolderSplat -Path $tempFolderPath -Force -PassThru
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
