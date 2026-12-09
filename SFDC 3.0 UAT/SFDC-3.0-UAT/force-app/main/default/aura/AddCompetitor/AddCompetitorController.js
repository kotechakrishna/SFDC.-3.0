({
    doInit: function (component, event, helper) {
        var state = component.get("v.pageReference").state;
        component.set("v.ready", false);
        component.set("v.recordId", state.c__recordId);
        component.set("v.mode", state.c__mode);
        component.set("v.ready", true);
    }
})