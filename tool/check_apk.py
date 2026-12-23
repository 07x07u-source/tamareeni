"""Static ZIP/ELF checks; this is not a 16KB-device runtime test."""
import json
import struct
import sys
import zipfile

result = []
with zipfile.ZipFile(sys.argv[1]) as archive:
    for name in archive.namelist():
        if not name.endswith('.so'):
            continue
        data = archive.read(name)
        if data[:4] != b'\x7fELF':
            raise ValueError(f'Invalid ELF: {name}')
        endian = '<' if data[5] == 1 else '>'
        elf64 = data[4] == 2
        offset = struct.unpack_from(endian + ('Q' if elf64 else 'I'), data, 32 if elf64 else 28)[0]
        size, count = struct.unpack_from(endian + 'HH', data, 54 if elf64 else 42)
        alignment = []
        for i in range(count):
            header = offset + i * size
            if struct.unpack_from(endian + 'I', data, header)[0] == 1:
                alignment.append(struct.unpack_from(endian + ('Q' if elf64 else 'I'), data, header + (48 if elf64 else 28))[0])
        supported = all(a >= 16384 for a in alignment) if elf64 else None
        result.append({'library': name, 'elf64': elf64, 'load_alignments': alignment, 'aligned_16KB': supported})
print(json.dumps(result, indent=2))
if any(r['aligned_16KB'] is False for r in result):
    sys.exit(1)
