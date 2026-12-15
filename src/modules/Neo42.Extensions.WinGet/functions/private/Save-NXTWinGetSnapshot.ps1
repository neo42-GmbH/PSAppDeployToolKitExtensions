function Save-NXTWinGetSnapshot {
	<#
	.SYNOPSIS
	Remembers the registered applications right before the installation, so the ones registered by the installer can be recognized.
	#>
	[CmdletBinding()]
	param ()
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			if (-not ([PSADTNXT.WinGet.Correlation.NxtDetectionState]$state = Get-NXTWinGetDetectionState -ADTSession (Get-ADTSession))) { return }
			$state.Correlator.CaptureSnapshot([PSADT.Types.InstalledApplication[]]@(Get-NXTApplication -Store ARP))
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
