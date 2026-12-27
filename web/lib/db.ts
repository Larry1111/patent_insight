import pg from "pg";

const holder = globalThis as { patentPool?: pg.Pool };

export async function rows<T extends pg.QueryResultRow>(sql: string, params: unknown[] = []): Promise<T[]> {
  if (!process.env.DATABASE_URL) throw new Error("DATABASE_URL is not set. See README.md.");
  holder.patentPool ??= new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 5 });
  return (await holder.patentPool.query<T>(sql, params)).rows;
}

export const close = () => holder.patentPool?.end();
