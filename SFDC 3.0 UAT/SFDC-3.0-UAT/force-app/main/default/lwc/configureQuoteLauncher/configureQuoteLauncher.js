import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';

const PAGE_COMPONENT = 'c__configureQuote';

/**
 * Headless "Configure Quote" quick action: opens c/configureQuote as a full page
 * in a new browser tab (falls back to the current tab if the popup is blocked).
 */
export default class ConfigureQuoteLauncher extends NavigationMixin(LightningElement) {
    @api recordId;

    @api invoke() {
        const url = `/lightning/cmp/${PAGE_COMPONENT}?c__recordId=${encodeURIComponent(this.recordId)}`;
        const opened = window.open(url, '_blank');
        if (!opened) {
            this[NavigationMixin.Navigate]({
                type: 'standard__component',
                attributes: { componentName: PAGE_COMPONENT },
                state: { c__recordId: this.recordId }
            });
        }
    }
}