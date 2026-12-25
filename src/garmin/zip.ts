import { crc32, inflateRawSync } from "node:zlib";
import { config } from "../config.js";
import { UserInputError } from "../errors.js";
import { GarminError } from "./errors.js";

const LOCAL_HEADER = 0x04034b50;
const DIRECTORY_HEADER = 0x02014b50;
const DIRECTORY_END = 0x06054b50;
const DIRECTORY_END_LENGTH = 22;
/** Stands for a size that only a ZIP64 record holds, which is not read here. */
const ZIP64_PLACEHOLDER = 0xffffffff;
const STORED = 0;
const DEFLATED = 8;

interface Entry { method: number; checksum: number; packedSize: number; size: number; offset: number }

const expectThat = (condition: boolean): void => {
  if (!condition) throw new Error("Not a readable ZIP.");
};

/** The end record is the last thing in the file, followed only by its comment. */
const findDirectoryEnd = (zip: Buffer): number => {
  for (let at = zip.length - DIRECTORY_END_LENGTH; at >= 0; at -= 1) {
    if (zip.readUInt32LE(at) === DIRECTORY_END && at + DIRECTORY_END_LENGTH + zip.readUInt16LE(at + 20) === zip.length) return at;
  }
  throw new Error("Not a complete ZIP.");
};

/** Read from the central directory, because the header in front of the data may lack the sizes. */
const findTrackEntry = (zip: Buffer): Entry | undefined => {
  const end = findDirectoryEnd(zip);
  let at = zip.readUInt32LE(end + 16);
  expectThat(at + zip.readUInt32LE(end + 12) === end);
  for (let left = zip.readUInt16LE(end + 10); left > 0; left -= 1) {
    expectThat(zip.readUInt32LE(at) === DIRECTORY_HEADER);
    const nameEnd = at + 46 + zip.readUInt16LE(at + 28);
    if (/\.(fit|gpx)$/i.test(zip.toString("utf8", at + 46, nameEnd))) {
      return {
        method: zip.readUInt16LE(at + 10),
        checksum: zip.readUInt32LE(at + 16),
        packedSize: zip.readUInt32LE(at + 20),
        size: zip.readUInt32LE(at + 24),
        offset: zip.readUInt32LE(at + 42)
      };
    }
    at = nameEnd + zip.readUInt16LE(at + 30) + zip.readUInt16LE(at + 32);
  }
  return undefined;
};

const unpack = (zip: Buffer, { method, checksum, packedSize, offset }: Entry): Buffer => {
  expectThat(zip.readUInt32LE(offset) === LOCAL_HEADER && (method === STORED || method === DEFLATED));
  const start = offset + 30 + zip.readUInt16LE(offset + 26) + zip.readUInt16LE(offset + 28);
  const packed = zip.subarray(start, start + packedSize);
  const content = method === STORED ? packed : inflateRawSync(packed, { maxOutputLength: config.maxUploadBytes });
  expectThat(crc32(content) === checksum);
  return content;
};

/** The first .fit or .gpx. A ZIP that cannot be read is a `GarminError`, because the next download may be whole. */
export const firstTrackFile = (zip: Buffer): Buffer => {
  const tooLarge = (): UserInputError => new UserInputError("The track file is too large.");
  try {
    const entry = findTrackEntry(zip);
    if (!entry) throw new UserInputError("The ZIP contains no track file.");
    expectThat(entry.size !== ZIP64_PLACEHOLDER && entry.packedSize !== ZIP64_PLACEHOLDER);
    if (entry.size > config.maxUploadBytes || (entry.method === STORED && entry.packedSize > config.maxUploadBytes)) throw tooLarge();
    return unpack(zip, entry);
  } catch (error) {
    if (error instanceof UserInputError) throw error;
    if ((error as { code?: string }).code === "ERR_BUFFER_TOO_LARGE") throw tooLarge();
    throw new GarminError("unexpected", "Garmin sent a ZIP that cannot be read.");
  }
};
