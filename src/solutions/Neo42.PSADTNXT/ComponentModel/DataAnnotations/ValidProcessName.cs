using System;
using System.ComponentModel.DataAnnotations;
using PSADTNXT.IO;

namespace PSADTNXT.ComponentModel.DataAnnotations
{
	/// <summary>
	/// Validates that a value is a process name or a rooted path to a process image.
	/// </summary>
	[AttributeUsage(AttributeTargets.Property | AttributeTargets.Field | AttributeTargets.Parameter, AllowMultiple = false)]
	internal sealed class ValidProcessNameAttribute : ValidationAttribute
	{
		/// <summary>
		/// Whether the wildcard characters '*' and '?' are allowed. PSADT's ProcessDefinition does not support them.
		/// </summary>
		public bool AllowWildcards { get; set; }

		/// <summary>
		/// Initializes a new instance of the <see cref="ValidProcessNameAttribute"/> class.
		/// </summary>
		public ValidProcessNameAttribute()
			: base("The process name is not valid.")
		{
		}

		/// <summary>
		/// Validates the specified value.
		/// </summary>
		protected override ValidationResult IsValid(object? value, ValidationContext validationContext)
		{
			if (value is null || (value is string name && NxtPath.IsProcessNameOrRootedPath(name, AllowWildcards)))
			{
				return ValidationResult.Success!;
			}

			return new ValidationResult($"The value for '{validationContext.MemberName}' in '{validationContext.ObjectInstance.GetType().Name}' must be a process name or a rooted path.");
		}
	}
}
