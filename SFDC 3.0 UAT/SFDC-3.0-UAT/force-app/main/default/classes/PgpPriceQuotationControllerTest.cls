@IsTest
private class PgpPriceQuotationControllerTest {

    /**
     * Expected money prefix for the current org, following the Show Currency Symbol flag
     * (Quote_Display_Setting__mdt.Default). When the flag is off, money values have no prefix.
     * Derived from the controller so these assertions stay correct whatever the flag is set to.
     */
    private static String cur() {
        return PgpPriceQuotationController.getShowCurrencySymbol() ? 'Rs. ' : '';
    }

    /**
     * pgp sandbox test data: Account.Country__c is a required restricted picklist, the
     * Opportunity lookup filter needs a Branch account with the Sold To/Bill To/Ship To
     * grouping, and inserting a Product2 auto-creates its standard price book entries.
     */
    private static Id buildQuote(Integer lineCount) {
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                country = e.getValue();
                break;
            }
        }
        String grouping;
        for (Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe().getPicklistValues()) {
            if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') {
                grouping = e.getValue();
            }
        }
        Account acct = new Account(
            Name = 'SI2 Technologies',
            Country__c = country,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
            Partner_Function_Grouping__c = grouping
        );
        insert acct;

        Opportunity opp = new Opportunity(
            Name        = 'PGP Glass Opportunity',
            AccountId   = acct.Id,
            StageName   = 'Prospecting',
            CloseDate   = Date.today().addDays(30)
        );
        insert opp;

        Id stdPricebookId = Test.getStandardPricebookId();
        update new Pricebook2(Id = stdPricebookId, IsActive = true);

        Quote q = new Quote(
            Name          = 'Q-00145',
            OpportunityId = opp.Id,
            Pricebook2Id  = stdPricebookId
        );
        insert q;
        String currencyCode = (String) Database.query('SELECT CurrencyIsoCode FROM Quote WHERE Id = \'' + q.Id + '\'')[0].get('CurrencyIsoCode');

        Product2 prod = new Product2(Name = '11 ML INTERNATIONAL - EB405', ProductCode = 'EB405', IsActive = true);
        insert prod;
        PricebookEntry pbe = Database.query(
            'SELECT Id FROM PricebookEntry WHERE Product2Id = \'' + prod.Id + '\' AND Pricebook2Id = :stdPricebookId' +
            ' AND CurrencyIsoCode = :currencyCode LIMIT 1'
        );

        List<QuoteLineItem> items = new List<QuoteLineItem>();
        for (Integer i = 0; i < lineCount; i++) {
            items.add(new QuoteLineItem(
                QuoteId          = q.Id,
                PricebookEntryId = pbe.Id,
                Quantity         = 300000,
                UnitPrice        = 2250
            ));
        }
        if (!items.isEmpty()) {
            insert items;
        }
        return q.Id;
    }
    @IsTest
    static void getQuotationReturnsHeaderLinesAndTotals() {
        Id quoteId = buildQuote(2);

        Test.startTest();
        PgpPriceQuotationController.Quotation result =
            PgpPriceQuotationController.getQuotation(quoteId, 18);
        Test.stopTest();

        System.assertNotEquals(null, result, 'A quotation should be returned.');
        System.assertEquals(2, result.lines.size(), 'Both line items should be rendered.');
        System.assert(!result.headerRows.isEmpty(), 'The header grid should be populated.');
        System.assertEquals(3, result.headerRows[0].size(), 'The header grid is three cells wide.');
        System.assertEquals('18%', result.gstLabel, 'GST label should reflect the supplied rate.');
        System.assert(result.grandTotal.startsWith(cur()), 'Grand total should carry the currency prefix per the flag.');
        System.assert(result.totalWords.startsWith('Rupees '), 'Amount in words should be built.');
        System.assert(!result.lines[0].specRows.isEmpty(), 'Spec rows should be populated.');
    }

    @IsTest
    static void getQuotationHandlesQuoteWithNoLineItems() {
        Id quoteId = buildQuote(0);

        Test.startTest();
        PgpPriceQuotationController.Quotation result =
            PgpPriceQuotationController.getQuotation(quoteId, null);
        Test.stopTest();

        System.assertEquals(0, result.lines.size(), 'There should be no line blocks.');
        System.assertEquals('18%', result.gstLabel, 'A null rate should fall back to 18%.');
        System.assertEquals(cur() + '0.00', result.goodsValue, 'Goods value should be zero.');
    }

    @IsTest
    static void getQuotationRejectsMissingRecordId() {
        Boolean threw = false;
        Test.startTest();
        try {
            PgpPriceQuotationController.getQuotation(null, 18);
        } catch (AuraHandledException e) {
            threw = true;
        }
        Test.stopTest();
        System.assert(threw, 'A null quote id should raise an AuraHandledException.');
    }

    @IsTest
    static void generatePdfStoresAndLinksTheFile() {
        Id quoteId = buildQuote(1);

        Test.startTest();
        String docId = PgpPriceQuotationController.generatePdf(
            '<html><body><p>Price Quotation</p></body></html>', quoteId);
        Test.stopTest();

        System.assertNotEquals(null, docId, 'A ContentDocumentId should be returned.');

        List<ContentDocumentLink> links = [
            SELECT Id FROM ContentDocumentLink
            WHERE ContentDocumentId = :docId AND LinkedEntityId = :quoteId
        ];
        System.assertEquals(1, links.size(), 'The PDF should be linked to the quote.');

        ContentVersion cv = [
            SELECT Title, PathOnClient FROM ContentVersion
            WHERE ContentDocumentId = :docId LIMIT 1
        ];
        System.assert(cv.PathOnClient.endsWith('.pdf'), 'The stored file should be a PDF.');
        System.assert(cv.Title.startsWith('Q-00145 - Price Quotation '), 'File name carries the quote name / version: ' + cv.Title);
    }

    @IsTest
    static void apexHtmlBuildsBothLayoutsAndSavesPdf() {
        Id quoteId = buildQuote(1);
        QuoteLineItem li = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];
        // Amortization = Customer so the tooling is charged and printed (default PGP would zero it, 30-Oct-2026)
        update new QuoteLineItem(Id = li.Id, Deco_Tooling__c = 500, Development_Charges_Config__c = 'Customer');

        String productHtml = PgpPriceQuotationController.getQuotationHtml(quoteId, 18);
        System.assert(productHtml.contains('Price Quotation'), 'Title rendered.');
        System.assert(productHtml.contains('Product Details &amp; Price Build-up'), 'Product-Based block rendered.');
        System.assert(productHtml.contains('Tooling charge'), 'Tooling column shown when entered.');
        System.assert(!productHtml.contains('background:<') && !productHtml.contains('background:;'),
            'Summary header cells carry their colour, not other markup (case-insensitive name clash, 19-Oct-2026).');
        System.assert(productHtml.contains('background:#eef3f9;font-size:10px;color:#5b6b7d">Product</th>'), 'Summary header intact.');

        update new Quote(Id = quoteId, Pricing_Method__c = 'MOQ-Based');
        insert new List<Quote_Line_Pricing__c>{ moqTier(quoteId, li.Id, 1, 300000, true), moqTier(quoteId, li.Id, 2, 600000, false) };
        String moqHtml = PgpPriceQuotationController.getQuotationHtml(quoteId, 18);
        System.assert(moqHtml.contains('MOQ Tier Pricing'), 'MOQ tier table rendered.');
        System.assert(moqHtml.contains('SELECTED'), 'Selected tier marked.');

        Test.startTest();
        String docId = PgpPriceQuotationController.generatePdfForQuote(quoteId, 18);
        Test.stopTest();
        System.assertEquals(1, [SELECT COUNT() FROM ContentDocumentLink WHERE ContentDocumentId = :docId AND LinkedEntityId = :quoteId],
            'Server-built PDF linked to the quote.');
    }

    @IsTest
    static void generatePdfRejectsEmptyHtml() {
        Id quoteId = buildQuote(0);
        Boolean threw = false;

        Test.startTest();
        try {
            PgpPriceQuotationController.generatePdf('   ', quoteId);
        } catch (AuraHandledException e) {
            threw = true;
        }
        Test.stopTest();

        System.assert(threw, 'Blank HTML should raise an AuraHandledException.');
    }

    /** The running user (field access via profile). */
    private static User pricingUser() {
        // Field access comes from the profile (the Configure Quote permission sets were removed 06-Oct-2026).
        return new User(Id = UserInfo.getUserId());
    }

    private static Quote_Line_Pricing__c moqTier(Id quoteId, Id lineId, Integer moqNo, Decimal qty, Boolean selected) {
        return new Quote_Line_Pricing__c(
            Quote__c = quoteId, Quote_Line_Item__c = lineId, Is_MOQ__c = true,
            MOQ_Number__c = moqNo, MOQ_Quantity__c = qty, Is_Selected__c = selected,
            Decoration_Type__c = 'Yes', Plain_Glass_Price__c = 2000 - moqNo * 100,
            Printing_Price__c = 300, Packing_Palletisation_Price__c = 50
        );
    }

    @IsTest
    static void moqBasedQuoteRendersTierTable() {
        System.runAs(pricingUser()) {
            Id quoteId = buildQuote(1);
            update new Quote(Id = quoteId, Pricing_Method__c = 'MOQ-Based');
            QuoteLineItem li = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];
            insert new List<Quote_Line_Pricing__c>{
                moqTier(quoteId, li.Id, 2, 100000, true),
                moqTier(quoteId, li.Id, 1, 50000, false),
                new Quote_Line_Pricing__c(Quote__c = quoteId, Quote_Line_Item__c = li.Id, Is_MOQ__c = true, MOQ_Number__c = 3)
            };

            Test.startTest();
            PgpPriceQuotationController.Quotation q = PgpPriceQuotationController.getQuotation(quoteId, 18);
            Test.stopTest();

            System.assert(q.isMoq, 'Pricing_Method__c = MOQ-Based should give the MOQ layout.');
            PgpPriceQuotationController.LineBlock b = q.lines[0];
            System.assert(b.hasTiers, 'MOQ tiers should be read from Quote_Line_Pricing__c.');
            System.assertEquals(2, b.tierHeaders.size(), 'The blank MOQ 3 column is not quoted.');
            System.assertEquals('MOQ 50,000', b.tierHeaders[0], 'Tiers are ordered by MOQ_Number__c.');
            System.assertEquals(1, b.selectedIndex, 'The Is_Selected__c tier is highlighted.');
            // selected tier: 1800 + 300 + 50 = 2150 per 1,000
            System.assertEquals(cur() + '2,150.00', b.totalPrice, 'Selected tier total (formula) per 1,000.');
            System.assert(b.selectedTierLabel.startsWith('MOQ 2'), 'Selected tier label: ' + b.selectedTierLabel);
            Boolean hasPrinting = false;
            for (PgpPriceQuotationController.TierRow r : b.tierRows) {
                hasPrinting = hasPrinting || r.label == 'Printing Price';
            }
            System.assert(hasPrinting, 'Decorated tiers show the printing row.');
            System.assert(!b.commercialRows.isEmpty() && !b.logisticsRows.isEmpty(), 'MOQ sections are built.');
            System.assert(q.subtitle.startsWith('MOQ-based pricing'), q.subtitle);
        }
    }

    @IsTest
    static void productBasedQuoteUsesDecorationRecord() {
        System.runAs(pricingUser()) {
            Id quoteId = buildQuote(2);
            update new Quote(Id = quoteId, Pricing_Method__c = 'Product-Based');
            List<QuoteLineItem> lines = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId ORDER BY LineNumber];
            for (QuoteLineItem li : lines) {
                li.Base_Price_PGL_Quoted__c = 2000;
                li.Deco_Tooling__c = 1000;
                li.Development_Charges_Config__c = 'Customer'; // charged, so tooling is included (30-Oct-2026)
            }
            update lines;
            insert new Quote_Line_Pricing__c(
                Quote__c = quoteId, Quote_Line_Item__c = lines[0].Id, Is_MOQ__c = false,
                Decoration_Type__c = 'Yes', Printing_Price__c = 250
            );

            Test.startTest();
            PgpPriceQuotationController.Quotation q = PgpPriceQuotationController.getQuotation(quoteId, 18);
            Test.stopTest();

            System.assert(!q.isMoq, 'Product-Based layout expected.');
            System.assertEquals(2, q.lines.size(), 'One block per line item.');
            System.assertEquals(cur() + '2,250.00', q.lines[0].totalPrice, 'Plain glass + printing per 1,000.');
            System.assertEquals(cur() + '2,000.00', q.lines[1].totalPrice, 'Undecorated line is plain glass only.');
            // 300,000 pcs: 2250 * 300 + 2000 * 300 = 12,75,000 goods; tooling 2,000
            System.assertEquals(cur() + '12,75,000.00', q.goodsValue, 'Goods value = price per 1,000 x qty.');
            System.assertEquals(cur() + '2,000.00', q.toolingTotal, 'Tooling = deco + glass tooling.');
            System.assert(!q.lines[0].termRows.isEmpty(), 'Terms rows are built.');
            System.assert(q.hasTooling, 'Tooling entered, so the tooling column and total are shown.');
            Set<String> labels = new Set<String>();
            for (List<PgpPriceQuotationController.Cell> row : q.lines[0].termRows) {
                for (PgpPriceQuotationController.Cell c : row) {
                    labels.add(c.label);
                }
            }
            System.assert(labels.contains('Deco Tooling Charge'), 'Entered tooling is printed.');
            System.assert(!labels.contains('Lead Time - Sampling'), 'Blank lead time is left out.');
            System.assert(PgpPriceQuotationController.isBlankValue('0.00', new PgpPriceQuotationController.FieldDef()), 'Zero counts as blank.');
            System.assert(!PgpPriceQuotationController.isBlankValue('1,000.00', new PgpPriceQuotationController.FieldDef()), 'Amount is a value.');
        }
    }

    @IsTest
    static void blankPricingMethodFallsBackToMoqRecords() {
        System.runAs(pricingUser()) {
            Id quoteId = buildQuote(1);
            QuoteLineItem li = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];
            insert moqTier(quoteId, li.Id, 1, 300000, false);

            PgpPriceQuotationController.Quotation q = PgpPriceQuotationController.getQuotation(quoteId, 18);

            System.assert(q.isMoq, 'MOQ records imply the MOQ layout when Pricing_Method__c is blank.');
            System.assertEquals(0, q.lines[0].selectedIndex, 'Tier matching the line quantity is selected.');
        }
    }
    @IsTest
    static void currencyUsesIndianGrouping() {
        System.assertEquals('0.00',        PgpPriceQuotationController.formatCurrency(0));
        System.assertEquals('999.00',      PgpPriceQuotationController.formatCurrency(999));
        System.assertEquals('1,000.00',    PgpPriceQuotationController.formatCurrency(1000));
        System.assertEquals('15,75,000.00',PgpPriceQuotationController.formatCurrency(1575000));
        System.assertEquals('1,23,45,678.90',
            PgpPriceQuotationController.formatCurrency(12345678.90));
        System.assertEquals('-1,000.00',   PgpPriceQuotationController.formatCurrency(-1000));
    }

    @IsTest
    static void usQuoteRendersUsPdf() {
        // [USA] Exercises the US PDF layout (PgpQuotationHtml.usBody): blocks A-F, the UFRS-22 glass-price-
        // incl-tariff row, and the UFRS-35 region-template entity/signatory/tax wording. The Quote before-save
        // flow re-derives Region__c from account/user country, so we build the US Quotation directly - the DB
        // US path (getQuotation reading Region__c) is covered by the US render in PgpUsQuoteControllerTest.
        PgpPriceQuotationController.Quotation q = new PgpPriceQuotationController.Quotation();
        q.region = 'US';
        q.customerName = 'US Test Co';
        q.us = new Map<String, String>{
            'tariffRecovery' => 'Yes', 'tariffPct' => '10%', 'tariffAmount' => '$ 190.00',
            'entityName' => 'PGP Glass USA, Inc.', 'signatory' => 'Jane Doe, VP Sales',
            'taxNote' => 'All prices in USD. No sales tax.', 'paymentNote' => 'Net 30 days',
            'incoTerm' => 'FOB', 'incoLocation' => 'NY Port', 'incoLocationId' => 'LOC9',
            'shippingFrom' => 'Plant 1', 'shipTo' => 'Customer DC', 'aql' => 'Customer',
            'tcTemplate' => 'US standard terms', 'paymentTerms' => 'Net 30', 'validUntil' => '2026-12-31',
            'annualQty' => '500,000', 'packaging' => 'Bulk', 'palletPrice' => '$ 20.00', 'tooling' => '$ 5,000.00'
        };
        q.usMoq = new List<List<String>>{
            new List<String>{ 'T1', '50', '$ 1,900.00', '$ 2,090.00' },
            new List<String>{ 'T2', '100', '$ 1,800.00', '$ 1,980.00' }
        };
        Test.startTest();
        String html = PgpQuotationHtml.body(q);
        Test.stopTest();
        System.assert(html.contains('PRICES'), 'US block B rendered');
        System.assert(html.contains('INCL. TARIFF'), 'UFRS-22 glass-price-incl-tariff row rendered');
        System.assert(html.contains('ACCEPTANCE'), 'US acceptance block rendered');
        System.assert(html.contains('PGP Glass USA, Inc.'), 'UFRS-35 entity name from the region template');
        System.assert(html.contains('Jane Doe'), 'UFRS-35 signatory from the region template');
    }

    @IsTest
    static void tariffAddsLineAndTotal() {
        Id quoteId = buildQuote(1);
        QuoteLineItem li = [SELECT Id FROM QuoteLineItem WHERE QuoteId = :quoteId LIMIT 1];
        update new Quote(Id = quoteId, Pricing_Method__c = 'Product-Based');
        update new QuoteLineItem(Id = li.Id, Tariff_Percentage__c = 5, Base_Price_PGL_Quoted__c = 2000);
        PgpPriceQuotationController.Quotation q = PgpPriceQuotationController.getQuotation(quoteId, 18);
        System.assert(q.hasTariff, 'Tariff entered on the line.');
        System.assert(q.tariffLabel.contains('5%'), q.tariffLabel);
        System.assert(q.tariffAmount.startsWith(cur()), q.tariffAmount);
        System.assertNotEquals(null, q.taxName, 'Tax name from the country setting.');
        String html = PgpPriceQuotationController.getQuotationHtml(quoteId, 18);
        System.assert(html.contains(q.tariffLabel), 'Tariff line printed in the PDF.');
    }

    @IsTest
    static void currencyPrefixFollowsQuoteCurrency() {
        System.assertEquals('Rs. ', PgpPriceQuotationController.prefixFor('INR'));
        System.assertEquals('Rs. ', PgpPriceQuotationController.prefixFor(null));
        System.assertEquals('USD ', PgpPriceQuotationController.prefixFor('USD'));
    }

    @IsTest
    static void numberDropsDecimals() {
        System.assertEquals('300',       PgpPriceQuotationController.formatNumber(300));
        System.assertEquals('3,00,000',  PgpPriceQuotationController.formatNumber(300000));
        System.assertEquals('0',         PgpPriceQuotationController.formatNumber(null));
    }

    @IsTest
    static void wordsCoverCroreLakhAndThousand() {
        System.assertEquals('Rupees Zero only',
            PgpPriceQuotationController.amountInWords(0));
        System.assertEquals('Rupees Nineteen only',
            PgpPriceQuotationController.amountInWords(19));
        System.assertEquals('Rupees Forty Five only',
            PgpPriceQuotationController.amountInWords(45));
        System.assertEquals('Rupees One Hundred only',
            PgpPriceQuotationController.amountInWords(100));
        System.assertEquals('Rupees Two Lakh Fifty Thousand only',
            PgpPriceQuotationController.amountInWords(250000));
        System.assertEquals('Rupees One Crore Twenty Three Lakh only',
            PgpPriceQuotationController.amountInWords(12300000));
        System.assertEquals('Rupees Eighteen Lakh Fifty Eight Thousand Five Hundred only',
            PgpPriceQuotationController.amountInWords(1858500));
    }
}