type IndexableModel = {
  modelName: string;
  createIndexes(): Promise<unknown>;
  diffIndexes?(options?: { indexOptionsToCreate?: boolean }): Promise<{ toCreate: unknown[] }>;
};

export async function createMissingIndexes(model: IndexableModel) {
  // Index creation checks every declared index individually. On a warm Atlas
  // database a single metadata read is enough to skip that work. For missing
  // or conflicting definitions let Mongoose/MongoDB apply the original rules;
  // the comparison is only a fast path, never an instruction to drop indexes.
  if (model.diffIndexes) {
    const diff = await model.diffIndexes({ indexOptionsToCreate: true }).catch(() => null);
    if (diff && diff.toCreate.length === 0) return;
  }
  await model.createIndexes();
}

export async function ensureDatabaseIndexes(
  models: readonly IndexableModel[],
  onError: (err: unknown, modelName: string) => void,
) {
  await Promise.all(models.map(async (model) => {
    try {
      await createMissingIndexes(model);
    } catch (err) {
      onError(err, model.modelName);
    }
  }));
}
