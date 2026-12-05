import assert from 'node:assert/strict';
import test from 'node:test';
import mongoose from 'mongoose';
import { ensureDatabaseIndexes } from '../src/lib/database-indexes';

test('startup reports an index error without skipping other models', async () => {
  const errors: string[] = [];
  const failed = new Error('fixture conflict');
  let completed = false;
  await ensureDatabaseIndexes([
    { modelName: 'Conflict', async createIndexes() { throw failed; } },
    { modelName: 'Healthy', async createIndexes() { completed = true; } },
  ], (err, modelName) => {
    assert.equal(err, failed);
    errors.push(modelName);
  });
  assert.equal(completed, true);
  assert.deepEqual(errors, ['Conflict']);
});

const uri = process.env.PAIRZEE_TEST_MONGO;
test('startup adds missing indexes and preserves an existing operator index', { skip: !uri, timeout: 12_000 }, async () => {
  assert.ok(uri);
  const local = new URL(uri);
  assert.equal(local.protocol, 'mongodb:');
  assert.equal(local.hostname, '127.0.0.1', 'Run only against disposable localhost MongoDB');
  const conn = await mongoose.createConnection(uri, {
    dbName: `pairzee_index_test_${process.pid}_${Date.now()}`,
    autoIndex: false,
    serverSelectionTimeoutMS: 4_000,
  }).asPromise();
  try {
    const schema = new mongoose.Schema({ account: String, legacy: String });
    schema.index({ account: 1 }, { name: 'app_account_index' });
    const Model = conn.model('IndexFixture', schema);
    await Model.createCollection();
    await Model.collection.createIndex({ legacy: 1 }, { name: 'operator_legacy_index' });
    await ensureDatabaseIndexes([Model], (err) => { throw err; });
    const indexes = (await Model.collection.indexes()).map((index) => index.name);
    assert.ok(indexes.includes('app_account_index'));
    assert.ok(indexes.includes('operator_legacy_index'));
  } finally {
    await conn.dropDatabase().finally(() => conn.close());
  }
});
