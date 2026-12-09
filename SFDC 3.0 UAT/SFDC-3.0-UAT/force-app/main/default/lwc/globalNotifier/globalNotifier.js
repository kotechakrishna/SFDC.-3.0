import { LightningElement, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import USER_ID from '@salesforce/user/Id';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import FIRST_NAME from '@salesforce/schema/User.FirstName';

export default class GlobalNotifier extends LightningElement {
userFirstName = 'User';

// Personalize greeting
@wire(getRecord, { recordId: USER_ID, fields: [FIRST_NAME] })
wiredUser({ data }) {
const name = getFieldValue(data, FIRST_NAME);
if (name) this.userFirstName = name;
}

// Startup: show once per tab, then suppress nav toasts briefly to avoid duplicates
suppressionUntil = 0;
connectedCallback() {
try {
const shown = sessionStorage.getItem('gn_startup_shown');
if (!shown) {
this.showToast('startup');
sessionStorage.setItem('gn_startup_shown', 'true');
// Suppress nav-driven toasts for a short window to avoid double-fire
this.suppressionUntil = Date.now() + 1500;
}
} catch (e) {
this.showToast('startup');
this.suppressionUntil = Date.now() + 1500;
}
}

// Track last route and debounce to avoid duplicate toasts from router
lastNavKey = null;
debounceTimer = null;

@wire(CurrentPageReference)
onPageChange(pageRef) {
if (!pageRef) return;


// Suppress immediately after startup toast to avoid duplicates when landing on Home/Dashboards
if (Date.now() < this.suppressionUntil) return;

const target = this.getTarget(pageRef); // 'home' | 'dashboards' | null
if (!target) return;

// Build a route key to ignore repeat events for the same click
const type = (pageRef.type || '').toLowerCase();
const attrs = pageRef.attributes || {};
const apiName = (attrs.apiName || '').toLowerCase();
const pageName = (attrs.pageName || '').toLowerCase();
const objectApiName = (attrs.objectApiName || '').toLowerCase();
const recordId = (attrs.recordId || '').toLowerCase();
const navKey = `${type}|${apiName}|${pageName}|${objectApiName}|${recordId}`;

if (this.lastNavKey === navKey) return;
this.lastNavKey = navKey;

clearTimeout(this.debounceTimer);
this.debounceTimer = setTimeout(() => {
  this.showToast(target);
}, 120);
}

// Only match standard route types for Home and Dashboards
getTarget(pageRef) {
const type = (pageRef.type || '').toLowerCase();
const attrs = pageRef.attributes || {};
const apiName = (attrs.apiName || '').toLowerCase();
const pageName = (attrs.pageName || '').toLowerCase();
const objectApiName = (attrs.objectApiName || '').toLowerCase();


// Home tab
if (
  (type === 'standard__navitempage' && apiName === 'home') ||
  (type === 'standard__apppage' && pageName === 'home')
) {
  return 'home';
}

// Dashboards tab and dashboard pages
if (
  (type === 'standard__navitempage' && (apiName === 'dashboards' || apiName === 'dashboard')) ||
  (type === 'standard__objectpage' && objectApiName === 'dashboard') ||
  (type === 'standard__recordpage' && objectApiName === 'dashboard') ||
  type === 'standard__dashboard'
) {
  return 'dashboards';
}

return null;
}

showToast(target) {
const title = 'Hi User!';
const message = 'Please do Refresh the Dashboard to see the latest Data';


this.dispatchEvent(
  new ShowToastEvent({
    title,
    message: target === 'home' ? `🏠 ${message}` : `📊 ${message}`,
    variant: 'warning',   // visual emphasis (yellow)
    mode: 'dismissable'   // user can close; use 'pester' or 'sticky' if preferred
  })
);
}
}