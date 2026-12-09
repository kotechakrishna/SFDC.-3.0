import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';

const PAGE_COMPONENT = 'c__pgpUsQuote';

/**
 * [NEW - Configure Quote][USA] Headless "US Quote" quick action: opens c/pgpUsQuote as a
 * full page in a new browser tab (falls back to the current tab if the popup is blocked).
 * Mirrors c/configureQuoteLauncher. Shown only for US/Canada quotes via the Quote
 * record-page dynamic action.
 */
export default class PgpUsQuoteLauncher extends NavigationMixin(LightningElement) {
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