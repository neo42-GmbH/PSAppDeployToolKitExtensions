function New-NXTFolderWithPermission {
	<#
	.SYNOPSIS
	Creates a new folder with predefined permissions.
	.DESCRIPTION
	Creates a new folder with predefined permissions.
	.INPUTS
	System.String - The path to the folder(s) to create.
	.OUTPUTS
	System.IO.DirectoryInfo[] - The created folder(s).
	.PARAMETER Path
	The path to the folder to create.
	.PARAMETER FullControl
	The user(s) or group(s) to grant full control permissions to.
	.PARAMETER Write
	The user(s) or group(s) to grant write permissions to.
	.PARAMETER Modify
	The user(s) or group(s) to grant modify permissions to.
	.PARAMETER ReadAndExecute
	The user(s) or group(s) to grant read and execute permissions to.
	.PARAMETER Owner
	The user or group to set as the owner of the folder.
	.PARAMETER CustomDirectorySecurity
	A custom DirectorySecurity object to use as base for the folder permissions. Default is a new DirectorySecurity object.
	.PARAMETER Hide
	Specifies that the folder should be hidden.
	.PARAMETER Force
	Specifies that if the folder already exists, the defined permissions are applied to the existing folder instead of throwing an error. The content of the folder is kept.
	.PARAMETER Inherit
	Specifies that the folder should inherit permissions from the parent folder. Otherwise, the permissions are protected.
	.PARAMETER PassThru
	Returns the created folder if specified.
	.EXAMPLE
	New-NXTFolderWithPermission -Path 'C:\Temp\MyFolder' -FullControl 'DOMAIN\User1', 'BuiltinAdministratorsSid' -Write 'S-1-1-0' -Owner 'DOMAIN\User1'

	Creates a new folder at 'C:\Temp\MyFolder' with full control permissions for 'DOMAIN\User1' and 'Administrators', write permissions for 'Everyone', and sets 'DOMAIN\User1' as the owner.
	#>
	[Alias('New-NxtFolderWithPermissions')]
	[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseCompatibleTypes', '', Justification = 'Type depends on PSEdition')]
	[OutputType([System.IO.DirectoryInfo], [System.IO.DirectoryInfo[]])]
	[CmdletBinding(DefaultParameterSetName = 'Path', SupportsShouldProcess)]
	param (
		[Parameter(Position = 0, ParameterSetName = 'Path', Mandatory)]
		[SupportsWildcards()][ValidateNotNullOrEmpty()]
		[System.String[]]
		$Path,
		[Alias('FullControlPermissions')]
		[ValidateNotNullOrEmpty()]
		[PSADTNXT.Attributes.IdentityReferenceTransformation()]
		[System.Security.Principal.IdentityReference[]]
		$FullControl,
		[Alias('WritePermissions')]
		[ValidateNotNullOrEmpty()]
		[PSADTNXT.Attributes.IdentityReferenceTransformation()]
		[System.Security.Principal.IdentityReference[]]
		$Write,
		[Alias('ModifyPermissions')]
		[ValidateNotNullOrEmpty()]
		[PSADTNXT.Attributes.IdentityReferenceTransformation()]
		[System.Security.Principal.IdentityReference[]]
		$Modify,
		[Alias('ReadAndExecutePermissions')]
		[ValidateNotNullOrEmpty()]
		[PSADTNXT.Attributes.IdentityReferenceTransformation()]
		[System.Security.Principal.IdentityReference[]]
		$ReadAndExecute,
		[ValidateNotNull()]
		[PSADTNXT.Attributes.IdentityReferenceTransformation()]
		[System.Security.Principal.IdentityReference]
		$Owner,
		[ValidateNotNull()]
		[System.Security.AccessControl.DirectorySecurity]
		$CustomDirectorySecurity,
		[System.Management.Automation.SwitchParameter]
		$Hide,
		[System.Management.Automation.SwitchParameter]
		$Force,
		[System.Management.Automation.SwitchParameter]
		$Inherit,
		[System.Management.Automation.SwitchParameter]
		$PassThru
	)
	begin {
		Initialize-ADTFunction -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState
	}
	process {
		try {
			[System.Security.AccessControl.DirectorySecurity]$security = if ($null -ne $CustomDirectorySecurity) { $CustomDirectorySecurity } else { [System.Security.AccessControl.DirectorySecurity]::new() }
			if ($null -ne $Owner) { $security.SetOwner($Owner) }
			$security.SetAccessRuleProtection(-not $Inherit, $false)

			foreach ($permissionLevel in @('FullControl', 'Modify', 'Write', 'ReadAndExecute')) {
				foreach ($id in $PSBoundParameters[$permissionLevel]) {
					$security.AddAccessRule(
						[System.Security.AccessControl.FileSystemAccessRule]::new(
							$id,
							[System.Enum]::Parse([System.Security.AccessControl.FileSystemRights], $permissionLevel),
							@([System.Security.AccessControl.InheritanceFlags]::ContainerInherit, [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),
							[System.Security.AccessControl.PropagationFlags]::None,
							[System.Security.AccessControl.AccessControlType]::Allow
						)
					)
				}
			}

			foreach ($directory in (Resolve-NXTPath -LiteralPath $Path -IncludeNonExistent -Force -ProviderName 'FileSystem' -AsProviderPath -PathType 'Container')) {
				Write-ADTLogEntry -Message "Creating folder [$directory] with defined permissions."
				[System.IO.DirectoryInfo]$directory = [System.IO.DirectoryInfo]::new($directory)
				if ($PSCmdlet.ShouldProcess($directory, 'Create folder with permissions')) {
					if ($directory.Exists) {
						if (-not $Force) {
							[System.Collections.Hashtable]$errorParams = @{
								Exception         = [System.InvalidOperationException]::new("The directory [$directory] already exists. Cannot create folder with correct permission.")
								Category          = [System.Management.Automation.ErrorCategory]::ResourceExists
								ErrorId           = 'DirectoryExist'
								RecommendedAction = 'Remove the folder first or use the -Force parameter to ignore this issue.'
								TargetObject      = $directory
							}
							throw (New-ADTErrorRecord @errorParams)
						}
						Write-ADTLogEntry -Severity Warning -Message "The directory [$directory] was supposed to be created, but already existed. The [-Force] parameter was specified so the defined permissions will be applied to the existing directory."
					}
					[System.Boolean]$applyAcl = $directory.Exists -or $Inherit
					$directory = [PSADTNXT.IO.NxtPath]::CreateDirectory($directory.FullName, $security)
					## The security is ignored for existing directories and inherited permissions are not merged on creation, so it has to be applied afterwards.
					if ($applyAcl) {
						Set-Acl -LiteralPath $directory.FullName -AclObject $security
					}
					if ($Hide) { $directory.Attributes = $directory.Attributes -bor [System.IO.FileAttributes]::Hidden }
					$directory.Refresh()
					if ($PassThru) { $directory }
				}
			}
		}
		catch {
			Invoke-ADTFunctionErrorHandler -Cmdlet $PSCmdlet -SessionState $ExecutionContext.SessionState -ErrorRecord $_
		}
	}
	end {
		Complete-ADTFunction -Cmdlet $PSCmdlet
	}
}
