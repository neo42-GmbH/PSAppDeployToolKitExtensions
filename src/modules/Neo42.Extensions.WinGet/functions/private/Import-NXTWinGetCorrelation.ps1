function Import-NXTWinGetCorrelation {
	<#
	.SYNOPSIS
	Gets the application that was installed by this package, if it was stored in the package cache and is still installed.
	.DESCRIPTION
	Outputs nothing if there is no usable record, e.g. because an update of the application changed its registry key. The application is then detected by the WinGet manifest.
	#>
	[OutputType([PSADT.Types.InstalledApplication])]
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[ValidateNotNull()]
		[PSADTNXT.Foundation.NxtDeploymentSession]
		$ADTSession
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			# The package may be started from its source, so the record is always read from the package cache
			[System.String]$recordPath = [System.IO.Path]::Combine($ADTSession.NXT.Package.Directory.FullName, 'neo42-Install', [PSADTNXT.WinGet.Correlation.NxtCorrelationRecord]::FileName)
			if (-not [System.IO.File]::Exists($recordPath)) { return }

			[PSADTNXT.WinGet.Correlation.NxtCorrelationRecord]$record = [PSADTNXT.WinGet.Correlation.NxtCorrelationRecord]::Load($recordPath)
			[PSADT.Types.InstalledApplication[]]$applications = @(Get-NXTApplication -Store $record.Store -Identifier $record.Identifier)
			if ($applications.Length -eq 1) {
				Write-ADTLogEntry -Message "Using the application [$($applications[0].DisplayName)] with the key [$($record.Identifier)] that was installed by this package."
				return $applications[0]
			}

			Write-ADTLogEntry -Message "The application [$($record.DisplayName)] with the key [$($record.Identifier)] that was installed by this package does not exist anymore. Using the WinGet manifest instead."
		}
		catch {
			Write-ADTLogEntry -Severity Warning -Message "The application stored in the package cache could not be read. Using the WinGet manifest instead. Error: [$($_.Exception.Message)]"
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
