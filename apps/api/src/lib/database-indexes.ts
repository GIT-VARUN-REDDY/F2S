type IndexableModel = { modelName: string; createIndexes(): Promise<unknown> };

export async function ensureDatabaseIndexes(
  models: readonly IndexableModel[],
  onError: (err: unknown, modelName: string) => void,
) {
  // Existing databases may have indexes installed by older versions or their
  // operator. Build missing indexes without dropping those extra indexes.
  await Promise.all(models.map(async (model) => {
    try {
      await model.createIndexes();
    } catch (err) {
      onError(err, model.modelName);
    }
  }));
}
