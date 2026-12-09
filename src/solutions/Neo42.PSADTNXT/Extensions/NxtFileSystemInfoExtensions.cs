using System;
using System.IO;
using System.Linq;
using System.Text;

namespace PSADTNXT.Extensions
{
	public static class NxtFileSystemInfoExtensions
	{
		/// <summary>
		/// Gets the cumulative size of the file or directory represented by the FileSystemInfo object.
		/// If the FileSystemInfo is a FileInfo, it returns the file size.
		/// If it is a DirectoryInfo, it returns the total size of all files within the directory and its subdirectories.
		/// </summary>
		public static ulong GetSize(this FileSystemInfo fileSystemInfo)
		{
			if (fileSystemInfo is FileInfo fileInfo)
			{
				return (ulong)fileInfo.Length;
			}
			else if (fileSystemInfo is DirectoryInfo directoryInfo)
			{
				return (ulong)directoryInfo.GetFiles("*", SearchOption.AllDirectories).Sum(file => file.Length);
			}
			else
			{
				throw new NotSupportedException($"Unsupported FileSystemInfo type: {fileSystemInfo.GetType()}");
			}
		}

		/// <summary>
		/// Gets the section names of a portable executable (PE) file, e.g. ".text" or ".rsrc". Only the headers of the file are read.
		/// </summary>
		/// <param name="file">The file to read.</param>
		/// <returns>The section names in the order of the section table, or an empty array if the file is not a PE file.</returns>
		/// <exception cref="IOException"/>
		/// <exception cref="UnauthorizedAccessException"/>
		public static string[] GetPortableExecutableSectionNames(this FileInfo file)
		{
			if (file is null)
			{
				throw new ArgumentNullException(nameof(file));
			}

			using var reader = new BinaryReader(new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete));
			var stream = reader.BaseStream;

			// DOS header: "MZ" and the offset of the PE header at 0x3C
			if (stream.Length < 0x40 || reader.ReadUInt16() != 0x5A4D)
			{
				return [];
			}
			stream.Position = 0x3C;
			long peOffset = reader.ReadUInt32();

			// PE header: "PE\0\0", NumberOfSections at +6, SizeOfOptionalHeader at +20, section table after the 24 byte header and the optional header
			if (peOffset + 24 > stream.Length)
			{
				return [];
			}
			stream.Position = peOffset;
			if (reader.ReadUInt32() != 0x00004550)
			{
				return [];
			}
			stream.Position = peOffset + 6;
			var sectionCount = reader.ReadUInt16();
			stream.Position = peOffset + 20;
			var sectionTableOffset = peOffset + 24 + reader.ReadUInt16();
			if (sectionTableOffset + (sectionCount * 40L) > stream.Length)
			{
				return [];
			}

			// Section header: 8 byte name, padded with null characters
			var names = new string[sectionCount];
			for (var i = 0; i < sectionCount; i++)
			{
				stream.Position = sectionTableOffset + (i * 40L);
				names[i] = Encoding.UTF8.GetString(reader.ReadBytes(8)).TrimEnd('\0');
			}

			return names;
		}
	}
}
