/**
 * SampleRequestController
 * Controller for the Request Sample LWC component.
 * Handles parent context resolution, product lookup, address auto-population,
 * picklist value retrieval, and sample request record creation.
 */
public with sharing class SampleRequestController {

    // Resolves parent Account/Opportunity context in a single call
    @AuraEnabled
    public static Map<String, String> getParentContext(Id recordId, String objectApiName) {
        Map<String, String> context = new Map<String, String>();

        if (objectApiName == 'Opportunity') {
            List<Opportunity> opps = [
                SELECT AccountId, Account.Name, Name
                FROM Opportunity
                WHERE Id = :recordId
                LIMIT 1
            ];
            if (!opps.isEmpty()) {
                context.put('accountId', opps[0].AccountId);
                context.put('accountName', opps[0].Account?.Name ?? '');
                context.put('opportunityName', opps[0].Name);
            }
        } else if (objectApiName == 'Account') {
            List<Account> accs = [
                SELECT Id, Name
                FROM Account
                WHERE Id = :recordId
                LIMIT 1
            ];
            if (!accs.isEmpty()) {
                context.put('accountId', accs[0].Id);
                context.put('accountName', accs[0].Name);
            }
        }
        return context;
    }

    // Retrieves picklist values for Plant, Courier, Sample Quality, and Status fields
    @AuraEnabled(cacheable=true)
    public static Map<String, List<Map<String, String>>> getPicklistValues() {
        Map<String, List<Map<String, String>>> result = new Map<String, List<Map<String, String>>>();

        result.put('plantValues', GenericUtility.getPicklistEntries(Sample_Request__c.Plant__c));
        result.put('courierValues', GenericUtility.getPicklistEntries(Sample_Request__c.Courier_Service_Provider__c));
        result.put('sampleQualityValues', GenericUtility.getPicklistEntries(Sample_Request__c.Sample_Quality__c));
        result.put('statusValues', GenericUtility.getPicklistEntries(Sample_Request__c.Status__c));

        return result;
    }

    // Retrieves active products for the product selection dropdown in the LWC
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getProducts(String searchTerm) {
        return GenericUtility.searchActiveProducts(searchTerm, 50);
    }

    // Retrieves the Material Number (ProductCode or Unique_Product_SKU__c) for a selected product
    @AuraEnabled(cacheable=true)
    public static String getMaterialNumber(Id productId) {
        return GenericUtility.getMaterialCode(productId);
    }

    // Retrieves the Contact's "Other Address" custom fields for the Contact Address auto-populate.
    // Returns all seven address slots the Sample Request form shows (street/house, line 2, line 3,
    // supplementary, city, postal, country, region) sourced from Other_* fields on the Contact.
    @AuraEnabled
    public static Map<String, String> getContactAddress(Id contactId) {
        Map<String, String> addressMap = new Map<String, String>();
        if (contactId == null) {
            return addressMap;
        }
        // toLabel() returns the picklist's display LABEL instead of the API value, so a code
        // like 'IN' comes back as 'India' and matches the Country combobox options sourced
        // from Country_Meta_Data__mdt.MasterLabel.
        List<Contact> contacts = [
            SELECT Other_House_Number__c,
                   Other_Address_Line_1__c, Other_Address_Line_2__c, Other_Address_Line_3__c,
                   Other_City__c, Other_Zip_Postal_Code__c,
                   toLabel(Other_Country_value__c), toLabel(Other_Region_value__c)
            FROM Contact
            WHERE Id = :contactId
            LIMIT 1
        ];
        if (contacts.isEmpty()) {
            return addressMap;
        }
        Contact con = contacts[0];
        // SAP address layout: Address_Line_1 = Street (with house no.), Address_Line_2/3 = Street 2/3
        addressMap.put('street', joinStreetHouse(con.Other_House_Number__c, con.Other_Address_Line_1__c));
        addressMap.put('street2', con.Other_Address_Line_2__c ?? '');
        addressMap.put('street3', con.Other_Address_Line_3__c ?? '');
        addressMap.put('supplementary', '');
        addressMap.put('city', con.Other_City__c ?? '');
        addressMap.put('postalCode', con.Other_Zip_Postal_Code__c ?? '');
        addressMap.put('country', con.Other_Country_value__c ?? '');
        addressMap.put('state', con.Other_Region_value__c ?? '');
        return addressMap;
    }

    // Small helper: "<house> <street>" if both exist, else whichever one does.
    // House_Number fields are Text(10) in this schema.
    private static String joinStreetHouse(String house, String street) {
        String h = String.isNotBlank(house) ? house.trim() : '';
        String s = String.isNotBlank(street) ? street : '';
        if (h != '' && s != '') return h + ' ' + s;
        return h + s;
    }

    // Retrieves the Contact's "Corporate Address" custom fields for the Corporate Address auto-populate.
    // Contact.Corporate_Country__c is a text formula = TEXT(Account.Country__c) so it carries the
    // full country name, which matches the Country combobox options sourced from Country_Meta_Data__mdt.
    @AuraEnabled
    public static Map<String, String> getContactCorporateAddress(Id contactId) {
        Map<String, String> addressMap = new Map<String, String>();
        if (contactId == null) {
            return addressMap;
        }
        // Use the "_Name__c" text fields which hold full display names (e.g. 'India', 'Andhra
        // Pradesh') matching the Country/Region combobox options from Country_Meta_Data__mdt.
        // Fallbacks: picklist label via toLabel() for Country, then the formula-text Corporate_Country__c
        // (which is TEXT(Account.Country__c) and returns the API code, so it's a last resort).
        List<Contact> contacts = [
            SELECT Corporate_House_Number__c,
                   Corporate_Address_Line_1__c, Corporate_Address_Line_2__c, Corporate_Address_Line_3__c,
                   Corporate_City__c, Corporate_Zip_Postal_Code__c,
                   Corporate_Country_Name__c, Corporate_Country__c, Corporate_Region_Name__c,
                   toLabel(Corporate_Country_Value__c), toLabel(Corporate_Region_Value__c)
            FROM Contact
            WHERE Id = :contactId
            LIMIT 1
        ];
        if (contacts.isEmpty()) {
            return addressMap;
        }
        Contact con = contacts[0];
        String country = '';
        if (String.isNotBlank(con.Corporate_Country_Name__c)) {
            country = con.Corporate_Country_Name__c;
        } else if (String.isNotBlank(con.Corporate_Country_Value__c)) {
            country = con.Corporate_Country_Value__c;
        } else if (String.isNotBlank(con.Corporate_Country__c)) {
            country = con.Corporate_Country__c;
        }
        String region = String.isNotBlank(con.Corporate_Region_Name__c)
            ? con.Corporate_Region_Name__c
            : (con.Corporate_Region_Value__c ?? '');
        // SAP address layout: Address_Line_1 = Street (with house no.), Address_Line_2/3 = Street 2/3
        addressMap.put('street', joinStreetHouse(con.Corporate_House_Number__c, con.Corporate_Address_Line_1__c));
        addressMap.put('street2', con.Corporate_Address_Line_2__c ?? '');
        addressMap.put('street3', con.Corporate_Address_Line_3__c ?? '');
        addressMap.put('supplementary', '');
        addressMap.put('city', con.Corporate_City__c ?? '');
        addressMap.put('postalCode', con.Corporate_Zip_Postal_Code__c ?? '');
        addressMap.put('country', country);
        addressMap.put('state', region);
        return addressMap;
    }

    // Retrieves the Account billing address (Corporate Address) for auto-population
    @AuraEnabled
    public static Map<String, String> getAccountAddress(Id accountId) {
        Map<String, String> addressMap = new Map<String, String>();

        List<Account> accounts = [
            SELECT BillingStreet, BillingCity, BillingState,
                   BillingPostalCode, BillingCountry
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ];

        if (!accounts.isEmpty()) {
            Account acc = accounts[0];
            addressMap.put('street', acc.BillingStreet ?? '');
            addressMap.put('city', acc.BillingCity ?? '');
            addressMap.put('state', acc.BillingState ?? '');
            addressMap.put('postalCode', acc.BillingPostalCode ?? '');
            addressMap.put('country', acc.BillingCountry ?? '');
        }
        return addressMap;
    }

    // Retrieves the Account's "Branch Address" custom fields for the Ship To Address auto-populate.
    // The project stores the real branch address in Address_Line_1/2/3__c, House_Number__c, City__c,
    // Country__c (picklist), Region_SAP__c (picklist, label 'region' on the Branch layout — the
    // actual region data lives here, Region__c is unused on branch accounts), Zip_Postal_Code__c.
    // toLabel() on the two picklists returns the display label which matches the Country/Region
    // combobox options sourced from Country_Meta_Data__mdt / Region_Meta_Data__mdt.
    @AuraEnabled
    public static Map<String, String> getShipToAddress(Id accountId) {
        Map<String, String> addressMap = new Map<String, String>();
        if (accountId == null) {
            return addressMap;
        }
        List<Account> accounts = [
            SELECT House_Number__c, Address_Line_1__c, Address_Line_2__c, Address_Line_3__c,
                   City__c, Zip_Postal_Code__c,
                   toLabel(Country__c), toLabel(Region_SAP__c)
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ];
        if (accounts.isEmpty()) {
            return addressMap;
        }
        Account acc = accounts[0];
        // Same as SAP: Address_Line_1 = Street (with house no.), Address_Line_2/3 = Street 2/3.
        // Street__c is retired ("Street (Old)") and never shows in SAP.
        addressMap.put('street', joinStreetHouse(acc.House_Number__c, acc.Address_Line_1__c));
        addressMap.put('street2', acc.Address_Line_2__c ?? '');
        addressMap.put('street3', acc.Address_Line_3__c ?? '');
        addressMap.put('supplementary', '');
        addressMap.put('city', acc.City__c ?? '');
        addressMap.put('postalCode', acc.Zip_Postal_Code__c ?? '');
        addressMap.put('country', acc.Country__c ?? '');
        addressMap.put('state', acc.Region_SAP__c ?? '');
        return addressMap;
    }

    // Retrieves the Account ID from an Opportunity for context resolution
    @AuraEnabled
    public static Id getAccountIdFromOpportunity(Id opportunityId) {
        List<Opportunity> opps = [
            SELECT AccountId
            FROM Opportunity
            WHERE Id = :opportunityId
            LIMIT 1
        ];

        if (!opps.isEmpty()) {
            return opps[0].AccountId;
        }
        return null;
    }

    // Retrieves Branch Accounts under the same Parent Entity as the given Account whose
    // Partner Function Grouping marks them as a valid Ship To (BP01 or BP05). If the given
    // Account is itself a Parent Entity, finds its Branch children. Returns id + name + parentName
    // so the Sample Request LWC can show them in a combobox.
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getShipToAccountsForEntity(Id accountId) {
        List<Map<String, String>> result = new List<Map<String, String>>();
        if (accountId == null) {
            return result;
        }
        List<Account> seedList = [
            SELECT Id, ParentId, RecordType.DeveloperName
            FROM Account WHERE Id = :accountId LIMIT 1
        ];
        if (seedList.isEmpty()) {
            return result;
        }
        Account seed = seedList[0];
        Id entityId = (seed.RecordType != null && seed.RecordType.DeveloperName == 'Parent_Entity')
            ? seed.Id
            : seed.ParentId;
        if (entityId == null) {
            return result;
        }
        Id branchRtId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
            .get('Branch').getRecordTypeId();
        // ORDER BP05 first so the LWC's auto-select-first-BP05 logic picks the right default
        // without needing a second scan on the client.
        for (Account branch : [
            SELECT Id, Name, Parent.Name, Partner_Function_Grouping__c
            FROM Account
            WHERE ParentId = :entityId
            AND RecordTypeId = :branchRtId
            AND Partner_Function_Grouping__c IN ('BP01', 'BP05')
            ORDER BY Partner_Function_Grouping__c ASC, Name ASC
        ]) {
            Map<String, String> entry = new Map<String, String>();
            entry.put('id', (String) branch.Id);
            entry.put('name', branch.Name);
            entry.put('parentName', branch.Parent?.Name ?? '');
            entry.put('partnerGrouping', branch.Partner_Function_Grouping__c ?? '');
            result.add(entry);
        }
        return result;
    }

    // Retrieves the active products on the given Opportunity's line items (id + name).
    // Used by the Sample Request LWC to populate a combobox restricted to products
    // already on the Opportunity when the request is launched from an Opportunity.
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getOpportunityProducts(Id opportunityId) {
        List<Map<String, String>> result = new List<Map<String, String>>();
        if (opportunityId == null) {
            return result;
        }
        for (OpportunityLineItem oli : [
            SELECT Product2Id, Product2.Name, Product2.ProductCode
            FROM OpportunityLineItem
            WHERE OpportunityId = :opportunityId
            AND Product2Id != null
            AND Product2.IsActive = true
        ]) {
            Map<String, String> entry = new Map<String, String>();
            entry.put('id', (String) oli.Product2Id);
            entry.put('name', oli.Product2.Name);
            entry.put('productCode', oli.Product2.ProductCode ?? '');
            result.add(entry);
        }
        return result;
    }

    // Retrieves the Sample Manager name and email from mapping based on Plant value
    @AuraEnabled
    public static String getSampleManager(String plantValue) {
        if (String.isBlank(plantValue)) {
            return '';
        }

        List<User_Matrix__c> mappings = [
            SELECT Sample_Manager__r.Name, Sample_Manager__r.Email
            FROM User_Matrix__c
            WHERE Manufacturing_Plant__c = :plantValue
            AND Sample_Manager__c != null
            LIMIT 1
        ];

        if (!mappings.isEmpty() && mappings[0].Sample_Manager__r != null) {
            String managerName = mappings[0].Sample_Manager__r.Name;
            String managerEmail = mappings[0].Sample_Manager__r.Email;
            if (String.isNotBlank(managerName) && String.isNotBlank(managerEmail)) {
                return managerName + ' (' + managerEmail + ')';
            } else if (String.isNotBlank(managerName)) {
                return managerName;
            } else if (String.isNotBlank(managerEmail)) {
                return managerEmail;
            }
        }
        return '';
    }

    // Retrieves a Sample_Request__c by its auto-number Name (e.g. 'SR-0010') for the
    // dispatch-detail LWC flow. Returns null when the input is blank or no match found.
    @AuraEnabled(cacheable=true)
    public static Sample_Request__c findRequestByName(String reqName) {
        if (String.isBlank(reqName)) {
            return null;
        }
        try {
            List<Sample_Request__c> rows = [
                SELECT Id, Name, Status__c, Tracking_Link__c, Dispatch_Due_Date__c,
                       Tracking_Number__c, Courier_Service_Provider__c,
                       Product__r.Name, Quantity__c, Plant__c,
                       Account__r.Name,
                       Street_House_Number__c, Street_2__c, Street_3__c,
                       City__c, Postal_Code__c, Region__c, Country__c,
                       Material_Number__c,
                       Requested_By__r.Name, Requested_By__r.Email
                FROM Sample_Request__c
                WHERE Name = :reqName
                LIMIT 1
            ];
            return rows.isEmpty() ? null : rows[0];
        } catch (Exception e) {
            throw new AuraHandledException('Unable to find Sample Request: ' + e.getMessage());
        }
    }

    // Updates dispatch-related fields on a Sample Request and marks it Dispatched.
    // Returns null when the dispatch email was sent; returns a reason string when the save
    // succeeded but the email could not be sent. The LWC shows that reason as a warning.
    @AuraEnabled
    public static String saveDispatchDetails(Id recordId, String trackingLink, Date dispatchDate, String courier, String trackingNumber) {
        if (recordId == null) {
            throw new AuraHandledException('Record Id is required.');
        }
        Sample_Request__c sr = new Sample_Request__c(Id = recordId);
        sr.Tracking_Link__c = trackingLink;
        sr.Dispatch_Due_Date__c = dispatchDate;
        if (String.isNotBlank(courier)) {
            sr.Courier_Service_Provider__c = courier;
        }
        if (String.isNotBlank(trackingNumber)) {
            sr.Tracking_Number__c = trackingNumber;
        }
        sr.Status__c = 'Dispatched';
        try {
            update sr;
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        }
        return sendDispatchEmail(recordId);
    }

    // Sends the dispatch confirmation email to the Contact on the Sample Request.
    // Sender display name + reply-to are set to the Account Owner so replies route to them.
    // Returns null on success, or a short reason string the LWC surfaces as a warning.
    private static String sendDispatchEmail(Id recordId) {
        try {
            List<Sample_Request__c> rows = DispatchEmailHelper.loadRequest(recordId);
            if (rows.isEmpty()) return 'Record not found after save.';
            Sample_Request__c sr = rows[0];
            if (sr.Contact__c == null) {
                return 'No email sent: this Sample Request has no Contact selected.';
            }
            if (sr.Contact__r == null || String.isBlank(sr.Contact__r.Email)) {
                return 'No email sent: the Contact has no email address on their record.';
            }
            String toEmail = sr.Contact__r.Email;
            String ownerName  = sr.Account__r != null && sr.Account__r.Owner != null ? sr.Account__r.Owner.Name : UserInfo.getName();
            String ownerEmail = sr.Account__r != null && sr.Account__r.Owner != null ? sr.Account__r.Owner.Email : UserInfo.getUserEmail();

            // Body + subject come from the Sample_Dispatch_Customer email template (rendered for the
            // Sample Request). Owner name as sender name + reply-to: no Org-Wide Email Address here.
            Messaging.SendEmailResult[] results = DispatchEmailHelper.sendTemplated(
                'Sample_Dispatch_Customer', recordId, toEmail, ownerName, ownerEmail
            );
            if (results != null && results.size() > 0 && !results[0].isSuccess()) {
                Messaging.SendEmailError[] errs = results[0].getErrors();
                String msg = (errs != null && errs.size() > 0) ? errs[0].getMessage() : 'Unknown send failure.';
                return 'Email send failed: ' + msg;
            }
            return null;
        } catch (Exception e) {
            return 'Email send failed: ' + e.getMessage();
        }
    }

    // Searches contacts for an account: includes both direct contacts (AccountId) and related contacts (AccountContactRelation).
    // If no accountId is provided, searches all contacts matching the search term.
    @AuraEnabled
    public static List<Map<String, String>> searchContacts(String searchTerm, Id accountId) {
        String searchKey = '%' + (searchTerm ?? '') + '%';
        Map<Id, Map<String, String>> contactMap = new Map<Id, Map<String, String>>();

        if (accountId != null) {
            // Direct contacts (Contact.AccountId = accountId)
            for (Contact con : [
                SELECT Id, Name, Email, Account.Name
                FROM Contact
                WHERE AccountId = :accountId
                AND Name LIKE :searchKey
                ORDER BY Name ASC
                LIMIT 50
            ]) {
                Map<String, String> entry = new Map<String, String>();
                entry.put('id', con.Id);
                entry.put('name', con.Name);
                entry.put('email', con.Email ?? '');
                entry.put('accountName', con.Account?.Name ?? '');
                entry.put('relation', 'Direct');
                contactMap.put(con.Id, entry);
            }

            // Related contacts via AccountContactRelation (indirect/related contacts)
            for (AccountContactRelation acr : [
                SELECT ContactId, Contact.Name, Contact.Email, Contact.Account.Name
                FROM AccountContactRelation
                WHERE AccountId = :accountId
                AND Contact.Name LIKE :searchKey
                AND ContactId NOT IN :contactMap.keySet()
                ORDER BY Contact.Name ASC
                LIMIT 50
            ]) {
                Map<String, String> entry = new Map<String, String>();
                entry.put('id', acr.ContactId);
                entry.put('name', acr.Contact.Name);
                entry.put('email', acr.Contact.Email ?? '');
                entry.put('accountName', acr.Contact.Account?.Name ?? '');
                entry.put('relation', 'Related');
                contactMap.put(acr.ContactId, entry);
            }
        } else {
            // No account context - search all contacts
            for (Contact con : [
                SELECT Id, Name, Email, Account.Name
                FROM Contact
                WHERE Name LIKE :searchKey
                ORDER BY Name ASC
                LIMIT 50
            ]) {
                Map<String, String> entry = new Map<String, String>();
                entry.put('id', con.Id);
                entry.put('name', con.Name);
                entry.put('email', con.Email ?? '');
                entry.put('accountName', con.Account?.Name ?? '');
                entry.put('relation', '');
                contactMap.put(con.Id, entry);
            }
        }

        return contactMap.values();
    }

    // Creates a new Sample_Request__c record from the LWC form data
    @AuraEnabled
    public static Id submitSampleRequest(Map<String, Object> requestData) {
        Sample_Request__c sampleRequest = new Sample_Request__c();

        // Set lookup fields if provided
        if (requestData.containsKey('accountId') && requestData.get('accountId') != null) {
            sampleRequest.Account__c = (Id) requestData.get('accountId');
        }
        if (requestData.containsKey('opportunityId') && requestData.get('opportunityId') != null) {
            sampleRequest.Opportunity__c = (Id) requestData.get('opportunityId');
        }
        if (requestData.containsKey('contactId') && requestData.get('contactId') != null) {
            sampleRequest.Contact__c = (Id) requestData.get('contactId');
        }

        // Set product and material number fields
        sampleRequest.Product__c = (Id) requestData.get('productId');
        sampleRequest.Material_Number__c = (String) requestData.get('materialNumber');
        sampleRequest.Quantity__c = (Decimal) requestData.get('quantity');

        // Set address fields
        sampleRequest.Address_Type__c = (String) requestData.get('addressType');
        sampleRequest.Street_House_Number__c = (String) requestData.get('streetHouseNumber');
        sampleRequest.Street_2__c = (String) requestData.get('street2');
        sampleRequest.Street_3__c = (String) requestData.get('street3');
        sampleRequest.Supplementary_Address__c = (String) requestData.get('supplementaryAddress');
        sampleRequest.Postal_Code__c = (String) requestData.get('postalCode');
        sampleRequest.City__c = (String) requestData.get('city');
        sampleRequest.Country__c = (String) requestData.get('country');
        sampleRequest.Region__c = (String) requestData.get('region');

        // Set sample quality if provided
        if (requestData.containsKey('sampleQuality') && requestData.get('sampleQuality') != null) {
            sampleRequest.Sample_Quality__c = (String) requestData.get('sampleQuality');
        }

        // Set tracking fields
        if (requestData.containsKey('plant') && requestData.get('plant') != null) {
            sampleRequest.Plant__c = (String) requestData.get('plant');
        }
        if (requestData.containsKey('courierServiceProvider') && requestData.get('courierServiceProvider') != null) {
            sampleRequest.Courier_Service_Provider__c = (String) requestData.get('courierServiceProvider');
        }
        if (requestData.containsKey('trackingNumber') && requestData.get('trackingNumber') != null) {
            sampleRequest.Tracking_Number__c = (String) requestData.get('trackingNumber');
        }
        if (requestData.containsKey('remarks') && requestData.get('remarks') != null) {
            sampleRequest.Remarks__c = (String) requestData.get('remarks');
        }

        // Set additional email (CC recipients)
        if (requestData.containsKey('additionalEmail') && requestData.get('additionalEmail') != null) {
            sampleRequest.Additional_Email__c = (String) requestData.get('additionalEmail');
        }

        // Set sample manager from mapping
        if (requestData.containsKey('sampleManager') && requestData.get('sampleManager') != null) {
            sampleRequest.Sample_Manager__c = (String) requestData.get('sampleManager');
        }

        // Set status from request data (Draft or Requested)
        String statusValue = 'Draft';
        if (requestData.containsKey('status') && requestData.get('status') != null) {
            statusValue = (String) requestData.get('status');
        }
        sampleRequest.Status__c = statusValue;

        // Set Requested By from LWC (defaults to current user, but editable)
        if (requestData.containsKey('requestedById') && requestData.get('requestedById') != null) {
            sampleRequest.Requested_By__c = (Id) requestData.get('requestedById');
        } else {
            sampleRequest.Requested_By__c = UserInfo.getUserId();
        }

        insert sampleRequest;
        return sampleRequest.Id;
    }

}