import readXlsxFile from 'read-excel-file/node';
export async function readSyntheticWorkbook(buffer){
 if(!Buffer.isBuffer(buffer)||buffer.length>262144||buffer[0]!==80||buffer[1]!==75)throw Error('invalid workbook');
 const rows=await readXlsxFile(buffer);
 if(rows.length<2||rows.length>101||rows[0].length!==1||rows[0][0]!=='code')throw Error('invalid header');
 return rows.slice(1).map(r=>{if(r.length!==1||typeof r[0]!=='string'||!/^TEST-[A-Z0-9-]{1,64}$/.test(r[0]))throw Error('synthetic codes only');return r[0]});
}
