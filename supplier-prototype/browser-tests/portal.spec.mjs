import {test,expect} from '@playwright/test';
test('supplier portal mobile registration simulation',async({page})=>{await page.goto('/');await page.locator('#registerDemo input').fill('مورد تجريبي');await page.locator('#registerDemo button').click();await expect(page.locator('#approvalState')).toContainText('انتظار');await page.locator('#approveDemo').click();await expect(page.locator('#approvalState')).toContainText('معتمد');});

import ExcelJS from 'exceljs';
test('mobile supplier journey with XLSX, sale and withdrawal',async({page})=>{
 await page.goto('/');
 await page.locator('#registerDemo input').fill('Test supplier');await page.locator('#registerDemo button').click();await page.locator('#approveDemo').click();
 await page.locator('#network input').fill('Test network');await page.locator('#network button').click();
 await page.locator('#package input[name=name]').fill('Test package');await page.locator('#package input[name=price]').fill('500');await page.locator('#package input[name=cost]').fill('450');await page.locator('#package button').click();
 const w=new ExcelJS.Workbook();const s=w.addWorksheet('Codes');s.addRow(['code']);s.addRow(['TEST-001']);
 await page.locator('#csvFile').setInputFiles({name:'codes.xlsx',mimeType:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',buffer:Buffer.from(await w.xlsx.writeBuffer())});
 await expect(page.locator('#stock textarea')).toHaveValue('TEST-001');await page.locator('#stock button').click();await expect(page.locator('#inventory')).toContainText('1');
 await page.locator('#sale button').click();await expect(page.locator('#sales')).toContainText('450');
 await page.locator('#withdrawDemo input').fill('451');await page.locator('#withdrawDemo button').click();await expect(page.locator('#status')).toContainText('غير كافية');
 await page.locator('#withdrawDemo input').fill('450');await page.locator('#withdrawDemo button').click();await expect(page.locator('#withdrawList')).toContainText('450');
 await page.locator('#withdrawDemo input').fill('1');await page.locator('#withdrawDemo button').click();await expect(page.locator('#status')).toContainText('غير كافية');
});
