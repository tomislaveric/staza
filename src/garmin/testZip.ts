import { crc32, deflateRawSync } from "node:zlib";

export interface TestEntry {
  name: string;
  content: Buffer;
  deflate?: boolean;
  /** Sizes and checksum only in the central directory, as programs write it that do not know them beforehand. */
  streamed?: boolean;
  claimedSize?: number;
}

/** A ZIP for tests, built by hand so that it can also be a wrong one. */
export const testZip = (entries: TestEntry[], comment = ""): Buffer => {
  const files: Buffer[] = [];
  const directory: Buffer[] = [];
  let offset = 0;
  for (const { name, content, deflate = false, streamed = false, claimedSize = content.length } of entries) {
    const data = deflate ? deflateRawSync(content) : content;
    const nameBytes = Buffer.from(name);
    const flags = streamed ? 8 : 0;
    const method = deflate ? 8 : 0;
    const checksum = crc32(content);

    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(flags, 6);
    local.writeUInt16LE(method, 8);
    if (!streamed) {
      local.writeUInt32LE(checksum, 14);
      local.writeUInt32LE(data.length, 18);
      local.writeUInt32LE(claimedSize, 22);
    }
    local.writeUInt16LE(nameBytes.length, 26);
    // An extra field that only the local header has: the data does not start where the directory suggests.
    const extra = Buffer.from([0xfe, 0xca, 1, 0, 7]);
    local.writeUInt16LE(extra.length, 28);
    const file = Buffer.concat([local, nameBytes, extra, data]);

    const header = Buffer.alloc(46);
    header.writeUInt32LE(0x02014b50, 0);
    header.writeUInt16LE(flags, 8);
    header.writeUInt16LE(method, 10);
    header.writeUInt32LE(checksum, 16);
    header.writeUInt32LE(data.length, 20);
    header.writeUInt32LE(claimedSize, 24);
    header.writeUInt16LE(nameBytes.length, 28);
    header.writeUInt32LE(offset, 42);
    directory.push(header, nameBytes);

    let descriptor = Buffer.alloc(0);
    if (streamed) {
      descriptor = Buffer.alloc(16);
      descriptor.writeUInt32LE(0x08074b50, 0);
      descriptor.writeUInt32LE(checksum, 4);
      descriptor.writeUInt32LE(data.length, 8);
      descriptor.writeUInt32LE(claimedSize, 12);
    }
    files.push(file, descriptor);
    offset += file.length + descriptor.length;
  }
  const directorySize = directory.reduce((sum, part) => sum + part.length, 0);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(directorySize, 12);
  end.writeUInt32LE(offset, 16);
  end.writeUInt16LE(Buffer.byteLength(comment), 20);
  return Buffer.concat([...files, ...directory, end, Buffer.from(comment)]);
};
