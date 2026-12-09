({
    resolveParentContext : function(component) {
        var parentId = null;
        var parentObject = null;

        // Method 1: Try pageReference from lightning:isUrlAddressable
        var pageRef = component.get("v.pageReference");
        if (pageRef && pageRef.state) {
            var contextRef = pageRef.state.inContextOfRef;
            if (contextRef) {
                var parsed = this.decodeContextRef(contextRef);
                if (parsed) {
                    parentId = parsed.recordId;
                    parentObject = parsed.objectApiName;
                }
            }
        }

        // Method 2: Parse inContextOfRef from URL
        if (!parentId) {
            var url = window.location.href;
            var contextPattern = new RegExp("inContextOfRef=([^&]+)");
            var match = url.match(contextPattern);
            if (match) {
                var parsed = this.decodeContextRef(decodeURIComponent(match[1]));
                if (parsed) {
                    parentId = parsed.recordId;
                    parentObject = parsed.objectApiName;
                }
            }
        }

        if (parentId && parentObject) {
            component.set("v.parentRecordId", parentId);
            component.set("v.parentObjectApiName", parentObject);
        }
        component.set("v.isReady", true);
    },

    decodeContextRef : function(encoded) {
        try {
            var decoded = JSON.parse(atob(encoded));
            if (decoded && decoded.attributes) {
                return {
                    recordId: decoded.attributes.recordId,
                    objectApiName: decoded.attributes.objectApiName
                };
            }
        } catch (e1) {
            try {
                var decoded2 = JSON.parse(atob(decodeURIComponent(encoded)));
                if (decoded2 && decoded2.attributes) {
                    return {
                        recordId: decoded2.attributes.recordId,
                        objectApiName: decoded2.attributes.objectApiName
                    };
                }
            } catch (e2) {
                try {
                    var decoded3 = JSON.parse(decodeURIComponent(encoded));
                    if (decoded3 && decoded3.attributes) {
                        return {
                            recordId: decoded3.attributes.recordId,
                            objectApiName: decoded3.attributes.objectApiName
                        };
                    }
                } catch (e3) {
                    // All decode attempts failed
                }
            }
        }
        return null;
    }
})