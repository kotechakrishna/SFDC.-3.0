public without sharing class SalesOrderHandler {

    // SalesOrder field -> Order field: the common details every Sales Order takes from its Order, whoever creates it.
    // Contract_Order__c is not here: on Order it points to an Order, on SalesOrder to a SalesOrder.
    public static final Map<String, String> ORDER_FIELD_BY_SO_FIELD = new Map<String, String>{
        'SO_Reference_Id__c' => 'SO_Reference_Id__c',
        'Account__c' => 'Account__c',
        'Opportunity__c' => 'Opportunity__c',
        'Order_Type__c' => 'Order_Type__c',
        'Distribution_Channel__c' => 'Distribution_Channel__c',
        'Division__c' => 'Division__c',
        'Sales_Organization__c' => 'Sales_Org__c',
        'Cust_ref_PO__c' => 'Cust_ref_PO__c',
        'Cust_ref_PODate__c' => 'Cust_ref_PODate__c',
        'PO_Number__c' => 'Cust_ref_PO__c',
        'PO_Date__c' => 'Cust_ref_PODate__c',
        'Inco_Terms__c' => 'Inco_Terms__c',
        'Inco_Location__c' => 'Inco_Location__c',
        'Order_Reason__c' => 'Order_Reason__c',
        'Payment_Term__c' => 'Payment_Term__c',
        'Ship_To_Name__c' => 'Ship_To_Name__c',
        'Ship_to_Party__c' => 'Ship_to_Party__c',
        'Total_Order_Amount__c' => 'Total_Order_Amount__c',
        'Customer_Delivery_Date__c' => 'Customer_Delivery_Date__c',
        'Sales_Group__c' => 'Sales_Group__c',
        'Sales_office__c' => 'Sales_Office__c',
        'Repeat_Order__c' => 'Repeat_Order__c',
        'Shipping_Instructions__c' => 'Shipping_Instructions__c',
        'Shipping_Mark__c' => 'Shipping_Mark__c',
        'Notify_Party__c' => 'Notify_Party__c',
        'Marketing_Notes__c' => 'Marketing_Notes__c',
        'Product_Proposal_Items__c' => 'Product_Proposal_Items__c',
        'Additional_Terms__c' => 'Additional_Terms__c',
        'Printed_Doc_Notes_External__c' => 'Printed_Doc_Notes_External__c',
        'Header_Note_1__c' => 'Header_Note_1__c',
        'BillingAddress__Street__s' => 'BillingAddress__Street__s',
        'BillingAddress__City__s' => 'BillingAddress__City__s',
        'BillingAddress__StateCode__s' => 'BillingAddress__StateCode__s',
        'BillingAddress__PostalCode__s' => 'BillingAddress__PostalCode__s',
        'BillingAddress__CountryCode__s' => 'BillingAddress__CountryCode__s',
        'ShippingAddress__Street__s' => 'ShippingAddress__Street__s',
        'ShippingAddress__City__s' => 'ShippingAddress__City__s',
        'ShippingAddress__StateCode__s' => 'ShippingAddress__StateCode__s',
        'ShippingAddress__PostalCode__s' => 'ShippingAddress__PostalCode__s',
        'ShippingAddress__CountryCode__s' => 'ShippingAddress__CountryCode__s',
        'SAP_AccountNumber__c' => 'Account__r.AccountNumber',
        'Sold_To__c' => 'Sold_to_Party__c',
        'Sold_to_Party__c' => 'Sold_to_Party__r.AccountNumber',
        'Customer_Group_1__c' => 'Opportunity__r.Sales_Area__r.Customer_Group1__c',
        'Customer_Group_2__c' => 'Opportunity__r.Sales_Area__r.Customer_Group2__c',
        'Customer_Group_3__c' => 'Opportunity__r.Sales_Area__r.Customer_Group3__c',
        'Customer_Group_4__c' => 'Opportunity__r.Sales_Area__r.Customer_Group4__c',
        'Customer_Group_5__c' => 'Opportunity__r.Sales_Area__r.Customer_Group5__c',
        'Sales_Document_Type__c' => 'Order_Type__c',
        'Reference_Document_SAPNo__c' => 'Contract_Order__r.SO_Reference_Id__c'
    };

    // Billing address fallback when the Order has none: Bill-to Party account, else the Order's Account.
    private static final Map<String, String> ACCOUNT_BILLING_BY_SO_FIELD = new Map<String, String>{
        'BillingAddress__Street__s' => 'BillingStreet',
        'BillingAddress__City__s' => 'BillingCity',
        'BillingAddress__StateCode__s' => 'BillingStateCode',
        'BillingAddress__PostalCode__s' => 'BillingPostalCode',
        'BillingAddress__CountryCode__s' => 'BillingCountryCode'
    };

    // SAP address on the party Account (the one the Order's Bill To / Ship To Address text shows).
    private static final List<String> SAP_ADDRESS_FIELDS = new List<String>{
        'Address_Line_1__c', 'Address_Line_2__c', 'Address_Line_3__c', 'House_Number__c',
        'Zip_Postal_Code__c', 'City__c', 'Country__c', 'Region_SAP__c'
    };

    // SAP SD document category: G = contract (ZQC - Quantity Contract), C = order.
    public static String sdDocumentCategory(String orderType) {
        return orderType == null ? null : (orderType == 'ZQC' ? 'G' : 'C');
    }

    // Reads 'Field' or 'Rel__r.Field' paths; a missing parent gives null.
    private static Object valueAt(SObject rec, String path) {
        List<String> parts = path.split('\\.');
        for (Integer i = 0; i < parts.size() - 1 && rec != null; i++) {
            rec = rec.getSObject(parts[i]);
        }
        return rec?.get(parts[parts.size() - 1]);
    }

    public static String orderFieldsForQuery() {
        Set<String> fields = new Set<String>(ORDER_FIELD_BY_SO_FIELD.values());
        fields.addAll(new List<String>{ 'Id', 'Status__c', 'OwnerId', 'LoB__c', 'Bill_to_Party__c', 'Opportunity__r.SyncedQuoteId', 'Opportunity__r.Payment_Terms__c' });
        for (String accField : ACCOUNT_BILLING_BY_SO_FIELD.values()) {
            fields.add('Bill_to_Party__r.' + accField);
            fields.add('Account__r.' + accField);
        }
        for (String accField : SAP_ADDRESS_FIELDS) {
            fields.add('Bill_to_Party__r.' + accField);
            fields.add('Ship_to_Party__r.' + accField);
            fields.add('Account__r.' + accField);
        }
        return String.join(new List<String>(fields), ', ');
    }

    // onlyBlank keeps values already on the Sales Order (e.g. sent by SAP). Restricted picklist values the
    // Sales Order does not allow are skipped, so one bad value never blocks the whole save.
    public static void copyOrderDetails(SalesOrder__c so, Order__c ord, Boolean onlyBlank) {
        for (String soField : ORDER_FIELD_BY_SO_FIELD.keySet()) {
            Object value = valueAt(ord, ORDER_FIELD_BY_SO_FIELD.get(soField));
            Object current = so.get(soField);
            Boolean isBlank = current == null || current == false || (current instanceof String && String.isBlank((String) current));
            if (value != null && (!onlyBlank || isBlank) && isAllowed(soField, value)) {
                so.put(soField, value);
            }
        }
        // Payment term: the Order's wins; a blank one falls back to the Opportunity's.
        Object oppTerm = valueAt(ord, 'Opportunity__r.Payment_Terms__c');
        if (so.Payment_Term__c == null && oppTerm != null && isAllowed('Payment_Term__c', oppTerm)) {
            so.Payment_Term__c = (String) oppTerm;
        }
        String sdCategory = sdDocumentCategory(ord.Order_Type__c);
        if (sdCategory != null && (!onlyBlank || so.SD_Document_Category__c == null)) {
            so.SD_Document_Category__c = sdCategory;
        }
        if (String.isBlank(so.BillingAddress__Street__s) && String.isBlank(so.BillingAddress__City__s)) {
            String rel = ord.Bill_to_Party__c != null ? 'Bill_to_Party__r.' : 'Account__r.';
            for (String soField : ACCOUNT_BILLING_BY_SO_FIELD.keySet()) {
                Object value = valueAt(ord, rel + ACCOUNT_BILLING_BY_SO_FIELD.get(soField));
                if (value != null && isAllowed(soField, value)) {
                    so.put(soField, value);
                }
            }
        }
        // Still blank: the Bill-to / Ship-to Account's SAP address (else the Order's Account).
        copySapAddress(so, 'BillingAddress', ord.Bill_to_Party__c != null ? ord.getSObject('Bill_to_Party__r') : ord.getSObject('Account__r'));
        copySapAddress(so, 'ShippingAddress', ord.Ship_to_Party__c != null ? ord.getSObject('Ship_to_Party__r') : ord.getSObject('Account__r'));
        // Order LoB is 'Pharma (PH)'; SalesOrder LoB is restricted to the bare code 'PH'.
        String lob = ord.LoB__c?.contains('(') == true ? ord.LoB__c.substringBetween('(', ')') : ord.LoB__c;
        if (lob != null && (!onlyBlank || so.LoB__c == null) && isAllowed('LoB__c', lob)) {
            so.LoB__c = lob;
        }
    }

    private static void copySapAddress(SalesOrder__c so, String prefix, SObject party) {
        if (party == null || String.isNotBlank((String) so.get(prefix + '__Street__s'))
                || String.isNotBlank((String) so.get(prefix + '__City__s'))) {
            return;
        }
        Account a = (Account) party;
        // Street = the address lines only, in the same order as the Order's address text.
        List<String> street = AccountAddressText.lines(new Account(Address_Line_1__c = a.Address_Line_1__c,
            Address_Line_2__c = a.Address_Line_2__c, Address_Line_3__c = a.Address_Line_3__c, House_Number__c = a.House_Number__c));
        putIfAllowed(so, prefix + '__Street__s', street.isEmpty() ? null : String.join(street, '\n'));
        putIfAllowed(so, prefix + '__City__s', a.City__c);
        putIfAllowed(so, prefix + '__PostalCode__s', a.Zip_Postal_Code__c);
        // State needs its country; Account Country__c holds the ISO code (IN) the address picklist uses.
        if (putIfAllowed(so, prefix + '__CountryCode__s', a.Country__c)) {
            putIfAllowed(so, prefix + '__StateCode__s', stateCode(a.Region_SAP__c));
        }
    }

    private static Boolean putIfAllowed(SalesOrder__c so, String field, String value) {
        if (String.isBlank(value) || !isAllowed(field, value)) {
            return false;
        }
        so.put(field, value);
        return true;
    }

    private static Map<String, String> stateCodeByName;

    // SAP region (IN_06, label Gujarat) -> Salesforce state code (GJ), matched by state name.
    // ponytail: name match only; a name used by two countries' states is skipped (state left blank). Add a
    // region -> state mapping table if that ever matters.
    private static String stateCode(String region) {
        if (String.isBlank(region)) {
            return null;
        }
        if (stateCodeByName == null) {
            stateCodeByName = new Map<String, String>();
            for (Schema.PicklistEntry e : SalesOrder__c.BillingAddress__StateCode__s.getDescribe().getPicklistValues()) {
                String name = e.getLabel().toLowerCase();
                stateCodeByName.put(name, stateCodeByName.containsKey(name) ? null : e.getValue());
            }
        }
        for (Schema.PicklistEntry e : Account.Region_SAP__c.getDescribe().getPicklistValues()) {
            if (e.getValue() == region) {
                return stateCodeByName.get(e.getLabel().toLowerCase());
            }
        }
        return null;
    }

    private static Map<String, Schema.SObjectField> soFields;
    private static final Map<String, Set<String>> RESTRICTED_VALUES = new Map<String, Set<String>>();

    private static Boolean isAllowed(String soField, Object value) {
        if (soFields == null) {
            soFields = SalesOrder__c.SObjectType.getDescribe().fields.getMap();
        }
        return isAllowed('SalesOrder__c.' + soField, soFields.get(soField), value);
    }

    private static Boolean isLineAllowed(Schema.SObjectField field, Object value) {
        return isAllowed('SalesOrder_Line_Item__c.' + String.valueOf(field), field, value);
    }

    private static Boolean isAllowed(String key, Schema.SObjectField field, Object value) {
        if (!RESTRICTED_VALUES.containsKey(key)) {
            Schema.DescribeFieldResult d = field.getDescribe();
            Set<String> allowed;
            if (d.isRestrictedPicklist()) {
                allowed = new Set<String>();
                for (Schema.PicklistEntry e : d.getPicklistValues()) {
                    if (e.isActive()) {
                        allowed.add(e.getValue());
                    }
                }
            }
            RESTRICTED_VALUES.put(key, allowed);
        }
        Set<String> allowed = RESTRICTED_VALUES.get(key);
        return allowed == null || allowed.contains(String.valueOf(value));
    }

    public static void createSalesOrder(
        List<InvoiceWrapperClass.InvoiceWrapper> requestBodyList
    ){
        Map<String, SalesOrder__c> soByNumber = new Map<String, SalesOrder__c>();
        Map<String, List<SalesOrder_Line_Item__c>> soliByNumber = new Map<String, List<SalesOrder_Line_Item__c>>();
        Set<String> customerCodes = new Set<String>();
        Set<String> materialCodes = new Set<String>();

        for (InvoiceWrapperClass.InvoiceWrapper req : requestBodyList) {
            String soNumber = req.SALES_ORDER;
            if (String.isBlank(soNumber) || req.ORDER_ITEMS == null || req.ORDER_ITEMS.isEmpty()) {
                continue;
            }

            if (!soByNumber.containsKey(soNumber)) {
                SalesOrder__c so = new SalesOrder__c();
                so.SALES_ORDER__c = soNumber;
                so.Sales_Document__c = soNumber;
                so.SO_Reference_Id__c = soNumber;
                so.ORDER_STATUS__c = req.ORDER_STATUS;
                so.Order_Type__c = req.ORDER_TYPE;
                so.CONTRACT__c = req.CONTRACT;
                so.Division__c = req.DIVISION;
                so.Distribution_Channel__c = req.DISTR_CHANNEL;
                so.OPP_CODE__c = req.OPP_CODE;
                if (String.isNotBlank(req.OPP_RECORDID)) {
                    so.Opportunity__c = req.OPP_RECORDID;
                }
                if (String.isNotBlank(req.PO_DATE) && req.PO_DATE != 'null') {
                    try { so.PO_Date__c = Date.valueOf(req.PO_DATE); } catch (Exception e) { }
                }
                soByNumber.put(soNumber, so);
                soliByNumber.put(soNumber, new List<SalesOrder_Line_Item__c>());
            }

            for (InvoiceWrapperClass.ORDER_ITEMS item : req.ORDER_ITEMS) {
                if (item.ORDER_ITEM == null) {
                    continue;
                }
                SalesOrder_Line_Item__c soli = new SalesOrder_Line_Item__c();
                soli.SO_Unique_Value__c = soNumber + '-' + item.ORDER_ITEM;
                soli.Item_Description__c = item.MATERIAL_DES;
                soli.Order_Quantity__c = item.ITEM_QTY;
                soli.Item_Status__c = item.ITEM_STATUS;
                soli.Plant__c = item.PLANT;
                if (String.isNotBlank(item.MATERIAL_DES)) {
                    materialCodes.add(item.MATERIAL_DES);
                }
                if (String.isNotBlank(item.CUSTOMER_CODE)) {
                    customerCodes.add(item.CUSTOMER_CODE);
                }
                soliByNumber.get(soNumber).add(soli);
            }
        }

        if (soByNumber.isEmpty()) {
            return;
        }

        Map<String, Account> custToAcc = lookupAccounts(customerCodes);
        Map<String, Id> matToProductId = lookupProducts(materialCodes);

        setAccountOnHeaders(requestBodyList, soByNumber, custToAcc);

        Schema.SObjectField soExtId = SalesOrder__c.Fields.SALES_ORDER__c;
        Database.upsert(soByNumber.values(), soExtId, false);

        List<SalesOrder_Line_Item__c> allItems = new List<SalesOrder_Line_Item__c>();
        for (String soNumber : soByNumber.keySet()) {
            SalesOrder__c so = soByNumber.get(soNumber);
            if (so.Id == null) {
                continue;
            }
            for (SalesOrder_Line_Item__c soli : soliByNumber.get(soNumber)) {
                soli.SalesOrder__c = so.Id;
                if (String.isNotBlank(soli.Item_Description__c) && matToProductId.containsKey(soli.Item_Description__c)) {
                    soli.Product__c = matToProductId.get(soli.Item_Description__c);
                }
                allItems.add(soli);
            }
        }

        if (!allItems.isEmpty()) {
            Schema.SObjectField soliExtId = SalesOrder_Line_Item__c.Fields.SO_Unique_Value__c;
            Database.upsert(allItems, soliExtId, false);
        }
    }

    public static void createFromOrders(List<Order__c> orders) {
        List<SalesOrder__c> soList = new List<SalesOrder__c>();

        // Line items are created by SalesOrderFillFromOrder after the Sales Order is saved (same for SAP-created ones).
        for (Order__c ord : orders) {
            String soNumber = ord.SO_Reference_Id__c;

            SalesOrder__c so = new SalesOrder__c();
            so.SALES_ORDER__c = soNumber;
            so.Sales_Document__c = soNumber;
            so.SO_Reference_Id__c = soNumber;
            so.ORDER_STATUS__c = ord.Status__c;
            so.OwnerId = ord.OwnerId;
            so.Order_Id__c = ord.Id;
            so.Quote__c = ord.Opportunity__r?.SyncedQuoteId;
            copyOrderDetails(so, ord, false);
            soList.add(so);
        }

        if (soList.isEmpty()) {
            return;
        }

        Schema.SObjectField soExtId = SalesOrder__c.Fields.SALES_ORDER__c;
        List<Database.UpsertResult> soResults = Database.upsert(soList, soExtId, false);
        List<Error_Log__c> logs = new List<Error_Log__c>();
        for (Integer i = 0; i < soResults.size(); i++) {
            if (!soResults[i].isSuccess()) {
                logs.add(upsertError(soList[i].Order_Id__c, soResults[i]));
            }
        }

        if (!logs.isEmpty()) {
            try {
                ExceptionLogger.logErrorList(logs);
            } catch (Exception ignore) {
                // logging must never fail the order update
            }
        }
    }

    // One Sales Order line per Order line; SO_Unique_Value__c = SO number + item (10, 20, ...) makes re-runs update, not duplicate.
    public static List<SalesOrder_Line_Item__c> lineItemsFor(SalesOrder__c so, List<Order_Line_Item__c> orderLines) {
        List<SalesOrder_Line_Item__c> items = new List<SalesOrder_Line_Item__c>();
        Integer itemNumber = 10;
        for (Order_Line_Item__c oli : orderLines) {
            items.add(new SalesOrder_Line_Item__c(
                SalesOrder__c = so.Id,
                SO_Unique_Value__c = so.SALES_ORDER__c + '-' + String.valueOf(itemNumber),
                Opportunity_Line_Item__c = oli.Opportunity_Line_Item__c,
                Product__c = oli.Material__c,
                Order_Quantity__c = oli.Quantity__c,
                Item_Status__c = isLineAllowed(SalesOrder_Line_Item__c.Item_Status__c, oli.Item_Status__c) ? oli.Item_Status__c : null,
                Plant__c = isLineAllowed(SalesOrder_Line_Item__c.Plant__c, oli.Plant__c) ? oli.Plant__c : null,
                Customer_Delivery_Date__c = oli.Customer_Delivery_Date__c,
                Material__c = oli.Material__r?.ProductCode,
                Item_Description__c = oli.Material__r?.Name,
                Amount__c = oli.Amount__c,
                Storage_Location__c = isLineAllowed(SalesOrder_Line_Item__c.Storage_Location__c, oli.Storage_Location__c) ? oli.Storage_Location__c : null,
                Quality_Level__c = qualityLevel(oli.Quality_Level__c),
                SD_Document_Category__c = so.SD_Document_Category__c,
                Sales_Document_Type__c = so.Sales_Document_Type__c,
                SAP_Created_date__c = so.CreatedDate?.date()
            ));
            itemNumber += 10;
        }
        return items;
    }

    // Order line Quality Level is the bare code ('A'); the Sales Order line value is 'A - Premium Cosmetic'.
    private static String qualityLevel(String code) {
        if (String.isBlank(code)) {
            return null;
        }
        for (Schema.PicklistEntry e : SalesOrder_Line_Item__c.Quality_Level__c.getDescribe().getPicklistValues()) {
            if (e.isActive() && (e.getValue() == code || e.getValue().startsWith(code + ' '))) {
                return e.getValue();
            }
        }
        return null;
    }

    private static Error_Log__c upsertError(Id orderId, Database.UpsertResult result) {
        return ExceptionLogger.logError('SalesOrderHandler', 'createFromOrders', 'SalesOrderUpsertError',
            orderId == null ? null : String.valueOf(orderId),
            String.valueOf(result.getErrors()[0].getMessage()).left(255), true);
    }

    private static void setAccountOnHeaders(
        List<InvoiceWrapperClass.InvoiceWrapper> requestBodyList,
        Map<String, SalesOrder__c> soByNumber,
        Map<String, Account> custToAcc
    ) {
        for (InvoiceWrapperClass.InvoiceWrapper req : requestBodyList) {
            String soNumber = req.SALES_ORDER;
            if (String.isBlank(soNumber) || !soByNumber.containsKey(soNumber)) {
                continue;
            }
            SalesOrder__c so = soByNumber.get(soNumber);
            if (so.Account__c != null) {
                continue;
            }
            for (InvoiceWrapperClass.ORDER_ITEMS item : req.ORDER_ITEMS) {
                if (String.isNotBlank(item.CUSTOMER_CODE) && custToAcc.containsKey(item.CUSTOMER_CODE)) {
                    Account acc = custToAcc.get(item.CUSTOMER_CODE);
                    so.Account__c = acc.Id;
                    so.CUSTOMER_CODE__c = item.CUSTOMER_CODE;
                    so.OwnerId = acc.OwnerId;
                    break;
                }
            }
        }
    }

    private static Map<String, Account> lookupAccounts(Set<String> customerCodes) {
        Map<String, Account> result = new Map<String, Account>();
        if (customerCodes.isEmpty()) {
            return result;
        }
        for (Account acc : [SELECT Id, AccountNumber, OwnerId FROM Account WHERE AccountNumber IN :customerCodes]) {
            result.put(acc.AccountNumber, acc);
        }
        return result;
    }

    private static Map<String, Id> lookupProducts(Set<String> materialCodes) {
        Map<String, Id> result = new Map<String, Id>();
        if (materialCodes.isEmpty()) {
            return result;
        }
        for (Product2 p : [SELECT Id, ProductCode FROM Product2 WHERE ProductCode IN :materialCodes]) {
            result.put(p.ProductCode, p.Id);
        }
        return result;
    }
}