// Server-only parser. Inject a reviewed XLSX reader; never execute formulas or macros.
export async function readVoucherWorkbook(bytes,readWorkbook){
 if(!(bytes instanceof Uint8Array)||bytes.length>1048576||bytes.length<4||bytes[0]!==80||bytes[1]!==75)throw Error('invalid workbook');
 const rows=await readWorkbook(bytes,{maxRows:101,maxColumns:1,maxExpandedBytes:4194304,rejectFormulas:true,rejectMacros:true});
 if(!Array.isArray(rows)||rows.length<2||rows.length>101||rows[0]?.length!==1||rows[0][0]!=='code')throw Error('invalid header');
 return rows.slice(1).map(row=>{if(!Array.isArray(row)||row.length!==1||typeof row[0]!=='string'||!row[0].trim()||Buffer.byteLength(row[0])>4096)throw Error('invalid code');return row[0].trim()});
}
