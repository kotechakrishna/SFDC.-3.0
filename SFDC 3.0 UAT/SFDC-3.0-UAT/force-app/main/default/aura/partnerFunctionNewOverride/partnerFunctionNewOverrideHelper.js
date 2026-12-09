({
    // Parent record comes from inContextOfRef when New is clicked on a Sales Area or Account related list,
    // with backgroundContext / defaultFieldValues as fallbacks. Both stay empty on the Partner Functions tab.
    resolveSalesArea : function(component) {
        var salesAreaId = '';
        var businessPartnerId = '';
        var pageRef = component.get("v.pageReference");
        var state = pageRef && pageRef.state ? pageRef.state : {};
        if (state.inContextOfRef) {
            var parsed = this.decodeContextRef(state.inContextOfRef);
            var attributes = parsed && parsed.attributes ? parsed.attributes : {};
            if (attributes.objectApiName === 'Sales_Area__c') {
                salesAreaId = attributes.recordId;
            } else if (attributes.objectApiName === 'Account') {
                businessPartnerId = attributes.recordId;
            }
        }
        if (!salesAreaId && !businessPartnerId && state.backgroundContext) {
            // RegExp from a string: Aura strips "//" inside regex literals as a comment
            var background = this.safeDecode(state.backgroundContext);
            var saMatch = new RegExp('lightning/r/Sales_Area__c/([a-zA-Z0-9]{15,18})').exec(background);
            var accMatch = new RegExp('lightning/r/Account/([a-zA-Z0-9]{15,18})').exec(background);
            salesAreaId = saMatch ? saMatch[1] : '';
            businessPartnerId = !salesAreaId && accMatch ? accMatch[1] : '';
        }
        if (!salesAreaId && !businessPartnerId && state.defaultFieldValues) {
            var defaults = this.safeDecode(state.defaultFieldValues);
            var dfSaMatch = /Sales_Area__c=([a-zA-Z0-9]{15,18})/.exec(defaults);
            var dfBpMatch = /Business_Partner__c=([a-zA-Z0-9]{15,18})/.exec(defaults);
            salesAreaId = dfSaMatch ? dfSaMatch[1] : '';
            businessPartnerId = dfBpMatch ? dfBpMatch[1] : '';
        }
        // Re-render the LWC so a reused (cached) override opens a fresh popup
        component.set("v.isReady", false);
        component.set("v.salesAreaId", salesAreaId || '');
        component.set("v.businessPartnerId", businessPartnerId || '');
        window.setTimeout($A.getCallback(function() {
            if (component.isValid()) {
                component.set("v.isReady", true);
            }
        }), 0);
    },

    // A malformed % escape must not stop the popup from opening
    safeDecode : function(value) {
        try {
            return decodeURIComponent(value);
        } catch (e) {
            return value;
        }
    },

    // inContextOfRef is "1." + base64(JSON) (sometimes URL-encoded)
    decodeContextRef : function(encoded) {
        try {
            var value = decodeURIComponent(encoded);
            if (value.indexOf('1.') === 0) {
                value = value.substring(2);
            }
            return JSON.parse(atob(value));
        } catch (e) {
            return null;
        }
    }
})