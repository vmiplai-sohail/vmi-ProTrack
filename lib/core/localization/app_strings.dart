import 'package:flutter/material.dart';

enum AppLanguage {
  en('en', 'English', 'EN'),
  hi('hi', 'हिन्दी', 'HI'),
  mr('mr', 'मराठी', 'MR');

  const AppLanguage(this.code, this.nativeName, this.shortCode);
  final String code;
  final String nativeName;
  final String shortCode;

  Locale get locale => Locale(code);
}

/// Complete trilingual dictionary (English, Hindi, Marathi) — Stage 1.2.
/// Codes, part numbers, employee codes, customer names, machine numbers,
/// batch IDs, drawing references and engineering dimensions are NEVER translated.
class AppStrings {
  AppStrings(this.lang);
  final AppLanguage lang;

  String _pick(String en, String hi, String mr) => switch (lang) {
        AppLanguage.en => en,
        AppLanguage.hi => hi,
        AppLanguage.mr => mr,
      };

  // Global / Shared
  String get appName => 'VMI ProTrack';
  String get companyName => 'Vijaya Manohar Industries Pvt. Ltd.';
  String get demoBanner => _pick(
        'Demo Mode',
        'डेमो मोड',
        'डेमो मोड',
      );
  String get employeePortal => _pick(
        'Employee Tablet Portal',
        'कर्मचारी टैबलेट पोर्टल',
        'कर्मचारी टॅबलेट पोर्टल',
      );
  String get managementPortal => _pick(
        'Management Portal',
        'प्रबंधन पोर्टल',
        'व्यवस्थापन पोर्टल',
      );
  String get online => _pick('Online', 'ऑनलाइन', 'ऑनलाइन');
  String get offline => _pick('Offline', 'ऑफलाइन', 'ऑफलाइन');
  String get synchronizing =>
      _pick('Synchronizing', 'सिंक हो रहा है', 'सिंक होत आहे');
  String get syncAttention => _pick(
        'Sync Attention',
        'सिंक जांच आवश्यक',
        'सिंक तपासणी आवश्यक',
      );
  String get bannerOnline => _pick(
        'Online — All changes synchronized.',
        'ऑनलाइन — सभी बदलाव सिंक हैं।',
        'ऑनलाइन — सर्व बदल सिंक आहेत.',
      );
  String get bannerOffline => _pick(
        'Offline — Changes will sync once reconnected.',
        'ऑफलाइन — कनेक्शन मिलने पर बदलाव सिंक होंगे।',
        'ऑफलाइन — कनेक्शन आल्यावर बदल सिंक होतील.',
      );
  String get bannerSyncing => _pick(
        'Synchronizing saved entries...',
        'सहेजी गई प्रविष्टियाँ सिंक हो रही हैं...',
        'जतन केलेल्या नोंदी सिंक होत आहेत...',
      );
  String get bannerSyncAttention => _pick(
        'Some entries require attention before synchronization.',
        'सिंक से पहले कुछ प्रविष्टियों की जांच आवश्यक है।',
        'सिंकपूर्वी काही नोंदींची तपासणी आवश्यक आहे.',
      );
  String get logout => _pick('Logout', 'लॉग आउट', 'लॉग आउट');
  String get back => _pick('Back', 'वापस', 'मागे');
  String get cancel => _pick('Cancel', 'रद्द करें', 'रद्द करा');
  String get confirm => _pick('Confirm', 'पुष्टि करें', 'निश्चित करा');
  String get save => _pick('Save', 'सहेजें', 'जतन करा');
  String get saveDraft => _pick('Save Draft', 'ड्राफ्ट सहेजें', 'मसुदा जतन करा');
  String get submit => _pick('Submit', 'जमा करें', 'सबमिट करा');
  String get search => _pick('Search', 'खोजें', 'शोधा');
  String get viewAll => _pick('View All', 'सभी देखें', 'सर्व पहा');
  String get status => _pick('Status', 'स्थिति', 'स्थिती');
  String get active => _pick('Active', 'सक्रिय', 'सक्रिय');
  String get inactive => _pick('Inactive', 'निष्क्रिय', 'निष्क्रिय');
  String get approve => _pick('Approve', 'स्वीकृत करें', 'मंजूर करा');
  String get reject => _pick('Reject', 'अस्वीकार करें', 'नाकार करा');
  String get returnForCorrection => _pick(
        'Return for Correction',
        'सुधार हेतु लौटाएं',
        'दुरुस्तीसाठी परत पाठवा',
      );
  String get correctAndResubmit => _pick(
        'Correct & Resubmit',
        'सुधारें और पुनः जमा करें',
        'दुरुस्ती करून पुन्हा सबमिट करा',
      );
  String get language => _pick('Language', 'भाषा', 'भाषा');
  String get directEmployee => _pick('Direct', 'सीधा कर्मचारी', 'थेट कर्मचारी');
  String get contractEmployee => _pick('Contract', 'ठेका कर्मचारी', 'कंत्राटी कामगार');
  String get batch => _pick('Batch', 'बैच', 'बॅच');
  String get setup => _pick('Setup', 'सेटअप', 'सेटअप');
  String get rate => _pick('Rate', 'दर', 'दर');
  String get perNos => _pick('/ Nos', '/ नग', '/ नग');
  String get started => _pick('Started', 'शुरू', 'सुरू');
  String get job => _pick('Job', 'कार्य', 'काम');
  String get shiftDay => _pick('Day Shift', 'दिन शिफ्ट', 'दिवस शिफ्ट');
  String get shiftNight => _pick('Night Shift', 'रात शिफ्ट', 'रात्र शिफ्ट');
  String get operationalDate =>
      _pick('Operational Date', 'कार्य दिवस', 'कार्य दिवस');

  // Portal Entry
  String get portalSubtitle => _pick(
        'Industrial Production, Quality Inspection & Piece-Rate Earnings System',
        'औद्योगिक उत्पादन, गुणवत्ता निरीक्षण और पीस-रेट आय प्रबंधन प्रणाली',
        'औद्योगिक उत्पादन, गुणवत्ता तपासणी आणि पीस-रेट उत्पन्न व्यवस्थापन प्रणाली',
      );
  String get employeePortalDesc => _pick(
        'Shared shop-floor tablet login using Employee Code & 4-digit PIN.',
        'कर्मचारी कोड और 4-अंकीय पिन से टैबलेट लॉगिन।',
        'कर्मचारी कोड आणि 4-अंकी पिनने टॅबलेट लॉगिन.',
      );
  String get managementPortalDesc => _pick(
        'Plant Head, Operational Head, Production & Quality Supervisors.',
        'प्लांट हेड, ऑपरेशनल हेड, प्रोडक्शन एवं क्वालिटी सुपरवाइज़र।',
        'प्लांट हेड, ऑपरेशनल हेड, प्रॉडक्शन व क्वालिटी सुपरवायझर.',
      );
  String get openPortal => _pick('Open Portal', 'पोर्टल खोलें', 'पोर्टल उघडा');
  String get phase1Notice => _pick(
        'Piece-rate earnings only (attendance & payroll remain in PagarBook).',
        'केवल पीस-रेट आय (उपस्थिति और वेतन पेगरबुक में रहेगा)।',
        'फक्त पीस-रेट उत्पन्न (हजेरी व पगार पेगरबुकमध्ये राहील).',
      );

  // Employee Login
  String get enterEmployeeCode => _pick(
        'Select or Enter Employee Code',
        'कर्मचारी कोड चुनें या दर्ज करें',
        'कर्मचारी कोड निवडा किंवा टाका',
      );
  String get enterFourDigitPin => _pick(
        'Enter 4-Digit PIN',
        '4-अंकीय पिन दर्ज करें',
        '4-अंकी पिन टाका',
      );
  String get signIn => _pick('Sign In', 'लॉगिन करें', 'लॉगिन करा');
  String get clear => _pick('Clear', 'साफ़ करें', 'साफ करा');
  String get invalidPin => _pick(
        'Invalid PIN. Demo PIN is 1234.',
        'गलत पिन। डेमो पिन 1234 है।',
        'चुकीचा पिन. डेमो पिन 1234 आहे.',
      );
  String get registeredTabletBadge => _pick(
        'Authorized Shop-Floor Tablet',
        'अधिकृत शॉप-फ्लोर टैबलेट',
        'अधिकृत शॉप-फ्लोर टॅबलेट',
      );
  String get employeeNotFound => _pick(
        'Employee not found',
        'कर्मचारी नहीं मिला',
        'कर्मचारी सापडला नाही',
      );
  String get demoPinNotice => _pick(
        'DEMO PIN for active employees: 1234. Stage 2 uses hashed server-side PIN verification.',
        'सक्रिय डेमो कर्मचारियों का पिन: 1234। स्टेज 2 में सुरक्षित सर्वर सत्यापन होगा।',
        'सक्रिय डेमो कर्मचाऱ्यांचा पिन: 1234. स्टेज 2 मध्ये सुरक्षित सर्व्हर तपासणी होईल.',
      );

  // Employee Dashboard
  String get myProduction => _pick('My Production', 'मेरा उत्पादन', 'माझे उत्पादन');
  String get todayApprovedEarnings => _pick(
        "Today's Approved Earnings",
        'आज की स्वीकृत आय',
        'आजचे मंजूर उत्पन्न',
      );
  String get monthApprovedEarnings => _pick(
        'This Month Approved',
        'इस माह स्वीकृत आय',
        'चालू महिना मंजूर उत्पन्न',
      );
  String get pendingEarningsLabel => _pick(
        'Pending Approval Earnings',
        'लंबित स्वीकृति आय',
        'प्रलंबित मंजुरी उत्पन्न',
      );
  String get correctionRequired => _pick(
        'Correction Required',
        'सुधार आवश्यक',
        'दुरुस्ती आवश्यक',
      );
  String get pieceRateCleared => _pick(
        'FPI + Supervisor cleared',
        'FPI + सुपरवाइज़र स्वीकृत',
        'FPI + सुपरवायझर मंजूर',
      );
  String get awaitingApproval => _pick(
        'Pending QC / Supervisor',
        'QC / सुपरवाइज़र लंबित',
        'QC / सुपरवायझर प्रलंबित',
      );
  String get returnedEntriesSub => _pick(
        'entry(ies) returned',
        'प्रविष्टि(याँ) लौटाई गईं',
        'नोंद(ी) परत आल्या',
      );
  String get todayProduction =>
      _pick("Today's Production", 'आज का उत्पादन', 'आजचे उत्पादन');
  String get activeJobs => _pick('Active Jobs', 'सक्रिय कार्य', 'सक्रिय कामे');
  String get pendingFpi =>
      _pick('Pending FPI', 'लंबित FPI', 'प्रलंबित FPI');
  String get completedJobs =>
      _pick('Completed Jobs', 'पूर्ण कार्य', 'पूर्ण कामे');
  String get startProduction =>
      _pick('Start Production', 'उत्पादन शुरू करें', 'उत्पादन सुरू करा');
  String get activeProduction =>
      _pick('Active Jobs', 'सक्रिय कार्य', 'सक्रिय कामे');
  String get myEarnings => _pick('My Earnings', 'मेरी आय', 'माझे उत्पन्न');
  String get productionHistory =>
      _pick('Production History', 'उत्पादन इतिहास', 'उत्पादन इतिहास');
  String get completeProduction =>
      _pick('Complete Production', 'उत्पादन पूरा करें', 'उत्पादन पूर्ण करा');
  String get firstPieceInspection => _pick(
        'First Piece Inspection (FPI)',
        'प्रथम पीस निरीक्षण (FPI)',
        'प्रथम पीस तपासणी (FPI)',
      );
  String get idleLogoutNotice => _pick(
        'Auto-logout after 60s inactivity. Active jobs continue running.',
        '60 सेकंड निष्क्रिय रहने पर स्वतः लॉगआउट। सक्रिय कार्य चलते रहेंगे।',
        '60 सेकंद निष्क्रिय राहिल्यास आपोआप लॉगआउट. सक्रिय कामे सुरू राहतील.',
      );
  String get noActiveJobs => _pick(
        'No active production jobs. Tap Start Production to begin.',
        'कोई सक्रिय कार्य नहीं। शुरू करने के लिए उत्पादन शुरू करें दबाएं।',
        'सध्या कोणतेही सक्रिय काम नाही. सुरू करण्यासाठी उत्पादन सुरू करा दाबा.',
      );
  String get multiMachineHint => _pick(
        'Multiple machines can run simultaneously. Each keeps its own Batch, Job ID, FPI and Rate.',
        'एक साथ कई मशीनें चला सकते हैं। हर मशीन का अलग बैच, जॉब ID, FPI और दर रहेगी।',
        'एकाच वेळी अनेक मशीन्स चालवू शकता. प्रत्येकाची स्वतंत्र बॅच, जॉब ID, FPI आणि दर राहील.',
      );

  // Status-dependent FPI Actions
  String fpiActionLabel(String key) => switch (key) {
        'start_fpi' => _pick('Start FPI', 'FPI शुरू करें', 'FPI सुरू करा'),
        'continue_fpi' => _pick('Continue FPI', 'FPI जारी रखें', 'FPI सुरू ठेवा'),
        'view_submitted_fpi' =>
          _pick('View Submitted FPI', 'जमा FPI देखें', 'सबमिट FPI पहा'),
        'view_approved_fpi' =>
          _pick('View Approved FPI', 'स्वीकृत FPI देखें', 'मंजूर FPI पहा'),
        'view_rejection_reinspect' => _pick(
            'View Rejection & Reinspect',
            'अस्वीकृति देखें व पुनः जांच',
            'नाकारलेले पहा व पुन्हा तपासा',
          ),
        'perform_reinspection' =>
          _pick('Perform Reinspection', 'पुनः निरीक्षण करें', 'पुन्हा तपासणी करा'),
        'view_quality_hold' =>
          _pick('View Quality Hold', 'क्वालिटी होल्ड देखें', 'क्वालिटी होल्ड पहा'),
        _ => firstPieceInspection,
      };

  // Start Production & Batch
  String get businessUnit =>
      _pick('Business Unit', 'बिज़नेस यूनिट', 'बिझनेस युनिट');
  String get partSelection =>
      _pick('Select Part (Searchable)', 'पार्ट चुनें (खोजें)', 'पार्ट निवडा (शोधा)');
  String get searchPartHint => _pick(
        'Search part no, description or customer...',
        'पार्ट नंबर, नाम या ग्राहक खोजें...',
        'पार्ट नंबर, नाव किंवा ग्राहक शोधा...',
      );
  String get recentParts =>
      _pick('Recent Parts', 'हाल के पार्ट्स', 'अलीकडील पार्ट्स');
  String get autoSelectedSingle => _pick(
        'Auto-selected (single valid option)',
        'स्वतः चयनित (एकमात्र मान्य विकल्प)',
        'आपोआप निवडले (एकमेव वैध पर्याय)',
      );
  String get operation => _pick('Operation', 'ऑपरेशन', 'ऑपरेशन');
  String get machine => _pick('Machine', 'मशीन', 'मशीन');
  String get pieceRate => _pick('Piece Rate', 'पीस रेट', 'पीस रेट');
  String get productionType =>
      _pick('Production Mode', 'उत्पादन प्रकार', 'उत्पादन प्रकार');
  String get individual => _pick('Individual', 'व्यक्तिगत', 'वैयक्तिक');
  String get group => _pick('Group', 'समूह (ग्रुप)', 'गट (ग्रुप)');
  String get batchSelection =>
      _pick('Production Batch', 'उत्पादन बैच', 'उत्पादन बॅच');
  String get newBatchLabel => _pick(
        'New Batch (Fresh FPI Required)',
        'नया बैच (नया FPI अनिवार्य)',
        'नवीन बॅच (नवीन FPI आवश्यक)',
      );
  String get newBatchDesc => _pick(
        'Auto-generates unique Batch ID. Fresh FPI required even if machine setup is unchanged.',
        'स्वतः नया बैच नंबर बनेगा। सेटअप वही होने पर भी नया FPI अनिवार्य है।',
        'आपोआप नवीन बॅच क्रमांक तयार होईल. सेटअप तोच असला तरी नवीन FPI आवश्यक आहे.',
      );
  String get continueBatchLabel => _pick(
        'Continue Existing Batch',
        'मौजूदा बैच जारी रखें',
        'सध्याची बॅच सुरू ठेवा',
      );
  String get noCompatibleBatches => _pick(
        'No compatible open batch for this machine, part, operation and drawing revision.',
        'इस मशीन, पार्ट, ऑपरेशन और ड्रॉइंग रिवीजन के लिए कोई खुला बैच नहीं है।',
        'या मशीन, पार्ट, ऑपरेशन आणि ड्रॉइंग रिव्हिजनसाठी कोणतीही खुली बॅच नाही.',
      );
  String get holdBypassBlocked => _pick(
        'Unresolved Quality Hold on this setup! Resolve hold before starting a replacement batch.',
        'इस सेटअप पर अनसुलझा क्वालिटी होल्ड है! नया बैच शुरू करने से पहले होल्ड हल करें।',
        'या सेटअपवर प्रलंबित क्वालिटी होल्ड आहे! नवीन बॅच सुरू करण्यापूर्वी होल्ड सोडवा.',
      );
  String get startJobNow => _pick(
        'Confirm & Start Production',
        'पुष्टि करें और उत्पादन शुरू करें',
        'निश्चित करा व उत्पादन सुरू करा',
      );
  String get jobSummary =>
      _pick('Production Summary', 'उत्पादन सारांश', 'उत्पादन सारांश');
  String get personalAllocationNote => _pick(
        'Your personal group share',
        'आपका व्यक्तिगत समूह हिस्सा',
        'तुमचा वैयक्तिक गट हिस्सा',
      );

  // FPI Form
  String get fpiActualNotice => _pick(
        'Enter ACTUAL measured values only. Nominal values are never prefilled. Any mandatory NG triggers Quality Hold.',
        'केवल वास्तविक माप दर्ज करें। नॉमिनल मान पहले से नहीं भरे जाते। किसी भी NG माप पर क्वालिटी होल्ड लगेगा।',
        'फक्त प्रत्यक्ष मोजलेली मूल्ये टाका. नॉमिनल मूल्ये आधीच भरलेली नाहीत. कोणत्याही NG मुळे क्वालिटी होल्ड लागेल.',
      );
  String get fpiReadOnlyNotice => _pick(
        'Approved FPI is read-only. Observations cannot be overwritten.',
        'स्वीकृत FPI केवल पढ़ने योग्य है। माप बदले नहीं जा सकते।',
        'मंजूर FPI फक्त पाहण्यायोग्य आहे. नोंदी बदलता येत नाहीत.',
      );
  String get viewDrawing =>
      _pick('Reference Drawing', 'रेफरन्स ड्रॉइंग', 'संदर्भ ड्रॉइंग');
  String get submitFpi =>
      _pick('Submit First Piece Inspection', 'प्रथम पीस निरीक्षण जमा करें', 'प्रथम पीस तपासणी सबमिट करा');
  String get totalParams => _pick('Total', 'कुल', 'एकूण');
  String get completedParams => _pick('Completed', 'पूर्ण', 'पूर्ण');
  String get passedParams => _pick('Passed', 'OK', 'OK');
  String get failedParams => _pick('Failed (NG)', 'फेल (NG)', 'फेल (NG)');
  String get remainingParams => _pick('Remaining', 'शेष', 'उर्वरित');

  // Completion & Earnings Rules
  String get totalQuantity =>
      _pick('Total Original Production Qty', 'कुल मूल उत्पादन मात्रा', 'एकूण मूळ उत्पादित नग');
  String get rejectedQuantity =>
      _pick('Rejected Qty', 'रिजेक्टेड मात्रा', 'रिजेक्टेड नग');
  String get reworkQuantity =>
      _pick('Quantity Requiring Rework', 'रीवर्क मात्रा', 'रीवर्क आवश्यक नग');
  String get acceptedQuantity =>
      _pick('Accepted Qty', 'स्वीकृत मात्रा', 'मंजूर नग');
  String get payableOriginalQty =>
      _pick('Payable Original Qty', 'भुगतान योग्य मूल मात्रा', 'मोबदला पात्र मूळ नग');
  String get calculatedEarnings => _pick(
        'Calculated Piece-Rate Earnings',
        'गणना की गई पीस-रेट आय',
        'गणना केलेले पीस-रेट उत्पन्न',
      );
  String get earningsRuleHint => _pick(
        'Paid on Total Original Production (includes rejected qty). Rework additional rate = ₹0.',
        'भुगतान कुल मूल उत्पादन पर (रिजेक्टेड सहित)। रीवर्क अतिरिक्त दर = ₹0।',
        'मूळ एकूण उत्पादनावर (रिजेक्टेडसह) मोबदला. रीवर्क अतिरिक्त दर = ₹0.',
      );
  String get batchContinuesOption => _pick(
        'Complete My Production — Batch Continues',
        'मेरा उत्पादन पूरा — बैच जारी रहेगा',
        'माझे उत्पादन पूर्ण — बॅच सुरू राहील',
      );
  String get batchFinishedOption => _pick(
        'Complete My Production — Batch Finished',
        'मेरा उत्पादन पूरा — बैच समाप्त करें',
        'माझे उत्पादन पूर्ण — बॅच बंद करा',
      );
  String get submitForApproval => _pick(
        'Submit for Supervisor Approval',
        'सुपरवाइज़र स्वीकृति के लिए जमा करें',
        'सुपरवायझर मंजुरीसाठी सबमिट करा',
      );
  String get emptyHistory => _pick(
        'No production entries match the selected filter.',
        'चुने गए फ़िल्टर के लिए कोई उत्पादन रिकॉर्ड नहीं मिला।',
        'निवडलेल्या फिल्टरसाठी कोणतीही नोंद सापडली नाही.',
      );
  String get myEarningsNotice => _pick(
        'Personal piece-rate earnings only. This is NOT final net salary (attendance & payroll handled in PagarBook).',
        'केवल व्यक्तिगत पीस-रेट आय। यह अंतिम वेतन नहीं है (उपस्थिति व वेतन पेगरबुक में)।',
        'फक्त वैयक्तिक पीस-रेट उत्पन्न. हा अंतिम पगार नाही (हजेरी व पगार पेगरबुकमध्ये).',
      );

  // Status labels
  String fpiStatusLabel(String key) => switch (key) {
        'not_submitted' => _pick('Not Started', 'शुरू नहीं', 'सुरू नाही'),
        'draft' => _pick('Draft', 'ड्राफ्ट', 'मसुदा'),
        'pending_quality' => _pick('Pending Approval', 'गुणवत्ता लंबित', 'गुणवत्ता प्रलंबित'),
        'approved' => _pick('FPI Approved', 'FPI स्वीकृत', 'FPI मंजूर'),
        'rejected' => _pick('FPI Rejected', 'FPI अस्वीकृत', 'FPI नाकारले'),
        'reinspection_required' =>
          _pick('Reinspection Required', 'पुनः जांच आवश्यक', 'पुन्हा तपासणी आवश्यक'),
        'quality_hold' => _pick('Quality Hold', 'क्वालिटी होल्ड', 'क्वालिटी होल्ड'),
        _ => key,
      };

  String jobStatusLabel(String key) => switch (key) {
        'active' => active,
        'submitted' => _pick('Pending Approval', 'स्वीकृति लंबित', 'मंजुरी प्रलंबित'),
        'returned' => _pick('Returned', 'सुधार हेतु लौटाया', 'दुरुस्तीसाठी परत'),
        'approved' => _pick('Approved', 'स्वीकृत', 'मंजूर'),
        'quality_hold' => _pick('Quality Hold', 'क्वालिटी होल्ड', 'क्वालिटी होल्ड'),
        _ => key,
      };
}
