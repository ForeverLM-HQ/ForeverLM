// A canvas too large for one record, spread over several (docs/cloudkit-schema-design.md §3.5.3, the
// settings catalog's map.layoutPart.): the twin of Swift's CanvasParts.swift. Which part an entry is in
// has to be the same for every client that writes one. Vectors: schema/vectors/canvas-parts.json.

/** How many parts a canvas is spread over. */
export const CANVAS_PART_COUNT = 32;
/** The `version` of `map.layout.<id>` once its entries are in the parts. */
export const CANVAS_HEAD_VERSION = 2;
export const CANVAS_PART_KEY_PREFIX = "map.layoutPart.";

/** @param {string} canvasID @param {number} part */
export const canvasPartKey = (canvasID, part) => `${CANVAS_PART_KEY_PREFIX}${canvasID}.${String(part).padStart(2, "0")}`;

/**
 * The part an entry is in, by its key in the layout's `removed` (`p:<ref>`, `r:<regionID>`,
 * `e:<edgeID>`): FNV-1a, 32 bits, over the key's UTF-8.
 * @param {string} entryKey
 */
export function canvasPart(entryKey) {
  let hash = 2_166_136_261;
  for (const byte of new TextEncoder().encode(entryKey)) hash = Math.imul(hash ^ byte, 16_777_619) >>> 0;
  return hash % CANVAS_PART_COUNT;
}
