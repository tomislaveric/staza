import type { Pool } from "pg";
import type { Collectible, CollectibleCategory, CollectibleStatus, CollectibleType } from "../domain.js";

interface CollectibleRow {
  id: string;
  name: string;
  collectible_type: CollectibleType;
  latitude: number;
  longitude: number;
  radius_meters: number;
  description: string | null;
  elevation_m: number | null;
  status: CollectibleStatus;
  source_type: string | null;
  source_external_id: string | null;
  source_url: string | null;
  source_attribution: string | null;
  primary_category: CollectibleCategory | null;
  tags: string[];
  wikidata_qid: string | null;
  wikipedia_reference: string | null;
  enrichment_metadata: Record<string, unknown> | null;
}

const mapCollectible = (row: CollectibleRow): Collectible => ({
  id: row.id,
  name: row.name,
  type: row.collectible_type,
  latitude: row.latitude,
  longitude: row.longitude,
  radiusMeters: row.radius_meters,
  status: row.status,
  ...(row.description === null ? {} : { description: row.description }),
  ...(row.elevation_m === null ? {} : { elevationMeters: row.elevation_m }),
  ...(row.source_type === null || row.source_external_id === null
    ? {}
    : {
        source: {
          sourceType: row.source_type,
          sourceExternalId: row.source_external_id,
          ...(row.source_url === null ? {} : { sourceUrl: row.source_url }),
          ...(row.source_attribution === null ? {} : { sourceAttribution: row.source_attribution })
        }
      }),
  ...(row.primary_category === null ? {} : { primaryCategory: row.primary_category }),
  tags: row.tags,
  ...(row.wikidata_qid === null ? {} : { wikidataQid: row.wikidata_qid }),
  ...(row.wikipedia_reference === null ? {} : { wikipediaReference: row.wikipedia_reference }),
  ...(row.enrichment_metadata === null ? {} : { enrichmentMetadata: row.enrichment_metadata })
});

const SELECT_COLUMNS =
  "id, name, collectible_type, latitude, longitude, radius_meters, description, " +
  "elevation_m, status, source_type, source_external_id, source_url, source_attribution, " +
  "primary_category, tags, wikidata_qid, wikipedia_reference, enrichment_metadata";

export class CollectibleRepository {
  constructor(private readonly pool: Pool) {}

  async listAll(): Promise<Collectible[]> {
    const result = await this.pool.query<CollectibleRow>(
      `SELECT ${SELECT_COLUMNS} FROM collectibles ORDER BY id`
    );
    return result.rows.map(mapCollectible);
  }

  async upsertMany(collectibles: Collectible[]): Promise<number> {
    if (collectibles.length === 0) return 0;
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      for (const collectible of collectibles) {
        await client.query(
          `INSERT INTO collectibles (
            id, name, collectible_type, latitude, longitude, radius_meters, description,
            elevation_m, status, source_type, source_external_id, source_url, source_attribution,
            primary_category, tags, wikidata_qid, wikipedia_reference, enrichment_metadata
          ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14,
                    $15, $16, $17, $18)
          ON CONFLICT (id) DO UPDATE SET
            name = EXCLUDED.name,
            collectible_type = EXCLUDED.collectible_type,
            latitude = EXCLUDED.latitude,
            longitude = EXCLUDED.longitude,
            radius_meters = EXCLUDED.radius_meters,
            description = EXCLUDED.description,
            elevation_m = EXCLUDED.elevation_m,
            status = EXCLUDED.status,
            source_type = EXCLUDED.source_type,
            source_external_id = EXCLUDED.source_external_id,
            source_url = EXCLUDED.source_url,
            source_attribution = EXCLUDED.source_attribution,
            primary_category = EXCLUDED.primary_category,
            tags = EXCLUDED.tags,
            wikidata_qid = EXCLUDED.wikidata_qid,
            wikipedia_reference = EXCLUDED.wikipedia_reference,
            enrichment_metadata = EXCLUDED.enrichment_metadata,
            updated_at = now()`,
          [
            collectible.id,
            collectible.name,
            collectible.type,
            collectible.latitude,
            collectible.longitude,
            collectible.radiusMeters,
            collectible.description ?? null,
            collectible.elevationMeters ?? null,
            collectible.status ?? "published",
            collectible.source?.sourceType ?? null,
            collectible.source?.sourceExternalId ?? null,
            collectible.source?.sourceUrl ?? null,
            collectible.source?.sourceAttribution ?? null,
            collectible.primaryCategory ?? (collectible.type === "mountain_pass" ? "mountain_pass" : null),
            collectible.tags ?? [],
            collectible.wikidataQid ?? null,
            collectible.wikipediaReference ?? null,
            collectible.enrichmentMetadata ? JSON.stringify(collectible.enrichmentMetadata) : null
          ]
        );
      }
      await client.query("COMMIT");
      return collectibles.length;
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }
}
