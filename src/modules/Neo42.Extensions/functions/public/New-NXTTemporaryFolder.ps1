function New-NXTTemporaryFolder {
	<#
	.SYNOPSIS
	Creates a new temporary folder.
	.DESCRIPTION
	Creates a new numbered temporary folder in the hidden base folder [SystemDrive\n42Tmp]. The temporary folder inherits the permissions of the base folder.
	The permissions of the base folder are applied on every call, so a base folder created by someone else can not be used to tamper with the content.
	The base folder including all temporary folders is removed when the deployment session is closed.
	Requires an active neo42 deployment session for a machine part. User parts are not supported.
	.OUTPUTS
	System.IO.DirectoryInfo - The created temporary folder.
	.EXAMPLE
	New-NXTTemporaryFolder

	Will create a new folder.
	#>
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Downstream functions handle this.')]
	[CmdletBinding(SupportsShouldProcess)]
	[OutputType([System.IO.DirectoryInfo])]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			# The base folder is removed on close of a machine part session, see Close-NXTSession.
			if (-not (Test-ADTSessionActive) -or
				($adtSession = Get-ADTSession) -isnot [PSADTNXT.Foundation.NxtDeploymentSession] -or
				-not $adtSession.NXT.DeploymentType.IsMachinePart
			) {
				[System.Collections.Hashtable]$errorParams = @{
					Exception         = [System.InvalidOperationException]::new('Temporary folders can only be created in the machine part of an active neo42 deployment session.')
					Category          = [System.Management.Automation.ErrorCategory]::InvalidOperation
					ErrorId           = 'NoNxtMachinePartSession'
					RecommendedAction = 'Only call this function in the machine part of a neo42 deployment.'
				}
				throw (New-ADTErrorRecord @errorParams)
			}

			[System.IO.DirectoryInfo]$pathBase = [System.IO.Path]::Combine((Get-ADTEnvironmentTable).envSystemDrive + '\', 'n42Tmp')
			Write-ADTLogEntry -Message "Ensuring predefined permissions on base folder [$($pathBase.FullName)]."
			$null = New-NXTFolderWithPermission -Path $pathBase.FullName -Force -Hide -InformationAction SilentlyContinue -WarningAction SilentlyContinue `
				-Owner ([System.Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid) `
				-FullControl @([System.Security.Principal.WellKnownSidType]::LocalSystemSid, [System.Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid) `

			[System.UInt32]$folderNumber = $pathBase.EnumerateDirectories() | & {
				begin { [System.UInt32]$max = 0; [System.UInt32]$refStore = 0 }
				process { if ([System.UInt32]::TryParse($_.Name, [ref]$refStore) -and $refStore -gt $max) { $max = $refStore } }
				end { $max + 1 }
			}

			[System.String]$tempPath = [System.IO.Path]::Combine($pathBase.FullName, $folderNumber)
			Write-ADTLogEntry -Message "Creating temporary folder [$tempPath]."
			New-NXTFolderWithPermission -Path $tempPath -Inherit -PassThru -InformationAction SilentlyContinue
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
