/**
 * Backing controller of the EmailCard Visualforce component (shared card shell of the backend
 * emails): record link for the button, badge colours per tone and the footer variant.
 * No queries and no DML: it only builds strings from the attributes the template passes in.
 */
public with sharing class EmailCardController {
    public Id cardRecordId { get; set; }
    public String toneName { get; set; }
    public String footerType { get; set; }

    /** Lightning-redirecting record link: org My Domain + '/' + record Id. Null without a record. */
    public String recordUrl {
        get {
            if (cardRecordId == null) {
                return null;
            }
            return URL.getOrgDomainUrl().toExternalForm() + '/' + cardRecordId;
        }
    }

    public Boolean isCustomerFooter {
        get {
            return 'customer'.equalsIgnoreCase(footerType);
        }
    }

    public String badgeBackground { get { return colors()[0]; } }
    public String badgeColor { get { return colors()[1]; } }
    public String badgeBorder { get { return colors()[2]; } }

    // [background, text, border] for success | danger | info | warning | neutral (default)
    private List<String> colors() {
        String tone = toneName == null ? '' : toneName.toLowerCase();
        if (tone == 'success') {
            return new List<String>{ '#EBF7EE', '#2E844A', '#A8D5B5' };
        }
        if (tone == 'danger') {
            return new List<String>{ '#FDECEE', '#BA0517', '#F0A8AF' };
        }
        if (tone == 'info') {
            return new List<String>{ '#E8F3FC', '#0176D3', '#A9CDEF' };
        }
        if (tone == 'warning') {
            return new List<String>{ '#FFF4E5', '#9A5B00', '#F5C26B' };
        }
        return new List<String>{ '#F4F6F9', '#5B6B7D', '#DDE3EA' };
    }
}