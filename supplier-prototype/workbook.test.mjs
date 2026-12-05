import test from 'node:test';import assert from 'node:assert/strict';import {fixtureXlsx} from './fixture-xlsx.mjs';import {readSyntheticWorkbook} from './workbook.mjs';
test('native XLSX fixture',async()=>{assert.deepEqual(await readSyntheticWorkbook(fixtureXlsx()),['TEST-001']);await assert.rejects(readSyntheticWorkbook(fixtureXlsx('123')));});
