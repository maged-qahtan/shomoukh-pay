import test from 'node:test';import assert from 'node:assert/strict';import {fixtureXlsx} from './fixture-xlsx.mjs';import {readSyntheticWorkbook} from './workbook.mjs';
test('native XLSX fixture',async()=>{assert.deepEqual(await readSyntheticWorkbook(fixtureXlsx()),['TEST-001']);await assert.rejects(readSyntheticWorkbook(fixtureXlsx('123')));});
test('reject formula, entity and forged expanded size',async()=>{await assert.rejects(readSyntheticWorkbook(fixtureXlsx('</t></is><f>1+1</f><is><t>TEST-001')));await assert.rejects(readSyntheticWorkbook(fixtureXlsx('<!DOCTYPE x>')));const b=fixtureXlsx();b.writeUInt32LE(99999999,22);await assert.rejects(readSyntheticWorkbook(b));});

test('reject truncated archive, encrypted flags and unsupported parts',async()=>{
 const good=fixtureXlsx();
 await assert.rejects(readSyntheticWorkbook(good.subarray(0,good.length-1)));
 const encrypted=Buffer.from(good);encrypted.writeUInt16LE(1,6);await assert.rejects(readSyntheticWorkbook(encrypted));
 const bad=Buffer.from(good);const old=Buffer.from('xl/worksheets/sheet1.xml'),replacement=Buffer.from('xl/worksheets/sheet2.xml');let offset=0;while((offset=bad.indexOf(old,offset))!==-1){replacement.copy(bad,offset);offset+=old.length}await assert.rejects(readSyntheticWorkbook(bad));
 await assert.rejects(readSyntheticWorkbook(Buffer.alloc(262145)));
});
