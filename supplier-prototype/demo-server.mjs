import http from 'node:http';import {readFile} from 'node:fs/promises';import {readSyntheticWorkbook} from './workbook.mjs';
const assets={'/':'index.html','/supplier.js':'supplier.js','/model.mjs':'model.mjs'};
http.createServer(async(req,res)=>{res.setHeader('Cache-Control','no-store');res.setHeader('X-Content-Type-Options','nosniff');try{
 if(req.method==='POST'&&req.url==='/__demo/xlsx'){let n=0;const chunks=[];for await(const c of req){n+=c.length;if(n>262144){res.writeHead(413);res.end();return}chunks.push(c)}const codes=await readSyntheticWorkbook(Buffer.concat(chunks));res.setHeader('Content-Type','application/json');res.end(JSON.stringify(codes));return}
 if(req.method==='GET'&&Object.hasOwn(assets,req.url)){res.setHeader('Content-Type',req.url==='/'?'text/html; charset=utf-8':'text/javascript');res.end(await readFile(new URL(assets[req.url],import.meta.url)));return}
 res.writeHead(404);res.end();
 }catch{res.writeHead(400);res.end('invalid input')}}).listen(8765,'127.0.0.1');
