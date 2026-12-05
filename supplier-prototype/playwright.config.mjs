import {defineConfig} from '@playwright/test';
export default defineConfig({testDir:'./browser-tests',use:{baseURL:'http://127.0.0.1:8765',viewport:{width:390,height:844}},webServer:{command:'node demo-server.mjs',url:'http://127.0.0.1:8765',reuseExistingServer:false}});
