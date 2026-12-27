-- 列は NULL を許す。この列を知らないバージョンのアプリが、新しい列を挙げずに行を書くためである。
ALTER TABLE project_tech_stacks
    ADD COLUMN mobile_languages TEXT[],
    ADD COLUMN mobile_frameworks TEXT[],
    ADD COLUMN mobile_development_tools TEXT[],
    ADD COLUMN virtualization_tools TEXT[],
    ADD COLUMN network_devices TEXT[],
    ADD COLUMN data_platforms TEXT[],
    ADD COLUMN bi_tools TEXT[],
    ADD COLUMN etl_tools TEXT[],
    ADD COLUMN machine_learning_tools TEXT[],
    ADD COLUMN generative_ai_tools TEXT[],
    ADD COLUMN test_management_tools TEXT[],
    ADD COLUMN ai_tools TEXT[];

COMMENT ON COLUMN project_tech_stacks.mobile_languages IS 'モバイル開発言語';
COMMENT ON COLUMN project_tech_stacks.mobile_frameworks IS 'モバイルフレームワーク・ライブラリ';
COMMENT ON COLUMN project_tech_stacks.mobile_development_tools IS 'モバイル開発・配布ツール';
COMMENT ON COLUMN project_tech_stacks.virtualization_tools IS '仮想化';
COMMENT ON COLUMN project_tech_stacks.network_devices IS 'ネットワーク機器';
COMMENT ON COLUMN project_tech_stacks.data_platforms IS 'データ基盤';
COMMENT ON COLUMN project_tech_stacks.bi_tools IS 'BI';
COMMENT ON COLUMN project_tech_stacks.etl_tools IS 'ETL・ワークフロー';
COMMENT ON COLUMN project_tech_stacks.machine_learning_tools IS '機械学習';
COMMENT ON COLUMN project_tech_stacks.generative_ai_tools IS '生成AI開発';
COMMENT ON COLUMN project_tech_stacks.test_management_tools IS 'テスト管理・自動化';
COMMENT ON COLUMN project_tech_stacks.ai_tools IS 'AIツール';

INSERT INTO tech_stack_category_mst (code, main_category, sub_category) VALUES
    ('MOBILE_LANGUAGE', 'mobile', 'languages'),
    ('MOBILE_FRAMEWORK', 'mobile', 'frameworks'),
    ('MOBILE_DEVELOPMENT_TOOL', 'mobile', 'developmentTools'),
    ('INFRA_VIRTUALIZATION_TOOL', 'infrastructure', 'virtualizationTools'),
    ('INFRA_NETWORK_DEVICE', 'infrastructure', 'networkDevices'),
    ('DATA_AI_DATA_PLATFORM', 'dataAi', 'dataPlatforms'),
    ('DATA_AI_BI_TOOL', 'dataAi', 'biTools'),
    ('DATA_AI_ETL_TOOL', 'dataAi', 'etlTools'),
    ('DATA_AI_MACHINE_LEARNING_TOOL', 'dataAi', 'machineLearningTools'),
    ('DATA_AI_GENERATIVE_AI_TOOL', 'dataAi', 'generativeAiTools'),
    ('TOOLS_TEST_MANAGEMENT', 'tools', 'testManagementTools'),
    ('TOOLS_AI', 'tools', 'aiTools');

-- 名前が変わった製品は、過去に使った経験も選択できるように、前の名前と現在の名前の両方を候補にする。
INSERT INTO tech_stack_mst (id, name, category_code) VALUES
    -- モバイル / 言語
    (1001, 'Swift', 'MOBILE_LANGUAGE'),
    (1002, 'Objective-C', 'MOBILE_LANGUAGE'),
    (1003, 'Kotlin', 'MOBILE_LANGUAGE'),
    (1004, 'Java', 'MOBILE_LANGUAGE'),
    (1005, 'Dart', 'MOBILE_LANGUAGE'),

    -- モバイル / フレームワーク・ライブラリ
    (1041, 'SwiftUI', 'MOBILE_FRAMEWORK'),
    (1042, 'UIKit', 'MOBILE_FRAMEWORK'),
    (1043, 'Jetpack Compose', 'MOBILE_FRAMEWORK'),
    (1044, 'Flutter', 'MOBILE_FRAMEWORK'),
    (1045, 'React Native', 'MOBILE_FRAMEWORK'),
    (1046, 'Expo', 'MOBILE_FRAMEWORK'),
    (1047, 'Kotlin Multiplatform', 'MOBILE_FRAMEWORK'),
    (1048, '.NET MAUI', 'MOBILE_FRAMEWORK'),
    (1049, 'Xamarin', 'MOBILE_FRAMEWORK'),
    (1050, 'Ionic', 'MOBILE_FRAMEWORK'),
    (1051, 'RxSwift', 'MOBILE_FRAMEWORK'),
    (1052, 'Alamofire', 'MOBILE_FRAMEWORK'),
    (1053, 'Retrofit', 'MOBILE_FRAMEWORK'),
    (1054, 'Realm', 'MOBILE_FRAMEWORK'),
    (1055, 'Riverpod', 'MOBILE_FRAMEWORK'),

    -- モバイル / 開発・配布ツール
    (1081, 'Xcode', 'MOBILE_DEVELOPMENT_TOOL'),
    (1082, 'Android Studio', 'MOBILE_DEVELOPMENT_TOOL'),
    (1083, 'CocoaPods', 'MOBILE_DEVELOPMENT_TOOL'),
    (1084, 'Swift Package Manager', 'MOBILE_DEVELOPMENT_TOOL'),
    (1085, 'fastlane', 'MOBILE_DEVELOPMENT_TOOL'),
    (1086, 'TestFlight', 'MOBILE_DEVELOPMENT_TOOL'),
    (1087, 'App Store Connect', 'MOBILE_DEVELOPMENT_TOOL'),
    (1088, 'Google Play Console', 'MOBILE_DEVELOPMENT_TOOL'),
    (1089, 'Firebase Crashlytics', 'MOBILE_DEVELOPMENT_TOOL'),
    (1090, 'Firebase App Distribution', 'MOBILE_DEVELOPMENT_TOOL'),
    (1091, 'Bitrise', 'MOBILE_DEVELOPMENT_TOOL'),
    (1092, 'Codemagic', 'MOBILE_DEVELOPMENT_TOOL'),
    (1093, 'XCTest', 'MOBILE_DEVELOPMENT_TOOL'),
    (1094, 'Espresso', 'MOBILE_DEVELOPMENT_TOOL'),

    -- インフラ / 仮想化
    (1121, 'VMware vSphere', 'INFRA_VIRTUALIZATION_TOOL'),
    (1122, 'VMware ESXi', 'INFRA_VIRTUALIZATION_TOOL'),
    (1123, 'VMware vCenter', 'INFRA_VIRTUALIZATION_TOOL'),
    (1124, 'VMware NSX', 'INFRA_VIRTUALIZATION_TOOL'),
    (1125, 'VMware vSAN', 'INFRA_VIRTUALIZATION_TOOL'),
    (1126, 'VMware Horizon', 'INFRA_VIRTUALIZATION_TOOL'),
    (1127, 'Omnissa Horizon', 'INFRA_VIRTUALIZATION_TOOL'),
    (1128, 'VMware Cloud Foundation', 'INFRA_VIRTUALIZATION_TOOL'),
    (1129, 'Hyper-V', 'INFRA_VIRTUALIZATION_TOOL'),
    (1130, 'KVM', 'INFRA_VIRTUALIZATION_TOOL'),
    (1131, 'Proxmox VE', 'INFRA_VIRTUALIZATION_TOOL'),
    (1132, 'Nutanix AHV', 'INFRA_VIRTUALIZATION_TOOL'),
    (1133, 'XenServer', 'INFRA_VIRTUALIZATION_TOOL'),
    (1134, 'Citrix Virtual Apps and Desktops', 'INFRA_VIRTUALIZATION_TOOL'),

    -- インフラ / ネットワーク機器
    (1161, 'Cisco Catalyst', 'INFRA_NETWORK_DEVICE'),
    (1162, 'Cisco Nexus', 'INFRA_NETWORK_DEVICE'),
    (1163, 'Cisco ASA', 'INFRA_NETWORK_DEVICE'),
    (1164, 'Cisco Meraki', 'INFRA_NETWORK_DEVICE'),
    (1165, 'FortiGate', 'INFRA_NETWORK_DEVICE'),
    (1166, 'Palo Alto Networks', 'INFRA_NETWORK_DEVICE'),
    (1167, 'Juniper Networks', 'INFRA_NETWORK_DEVICE'),
    (1168, 'Arista', 'INFRA_NETWORK_DEVICE'),
    (1169, 'HPE Aruba Networking', 'INFRA_NETWORK_DEVICE'),
    (1170, 'F5 BIG-IP', 'INFRA_NETWORK_DEVICE'),
    (1171, 'A10 Thunder', 'INFRA_NETWORK_DEVICE'),
    (1172, 'Check Point', 'INFRA_NETWORK_DEVICE'),
    (1173, 'ヤマハ RTX', 'INFRA_NETWORK_DEVICE'),
    (1174, 'NEC UNIVERGE IX', 'INFRA_NETWORK_DEVICE'),
    (1175, 'アライドテレシス', 'INFRA_NETWORK_DEVICE'),

    -- データ分析・AI / データ基盤
    (1201, 'BigQuery', 'DATA_AI_DATA_PLATFORM'),
    (1202, 'Snowflake', 'DATA_AI_DATA_PLATFORM'),
    (1203, 'Amazon Redshift', 'DATA_AI_DATA_PLATFORM'),
    (1204, 'Amazon Athena', 'DATA_AI_DATA_PLATFORM'),
    (1205, 'Databricks', 'DATA_AI_DATA_PLATFORM'),
    (1206, 'Microsoft Fabric', 'DATA_AI_DATA_PLATFORM'),
    (1207, 'Azure Synapse Analytics', 'DATA_AI_DATA_PLATFORM'),
    (1208, 'Apache Spark', 'DATA_AI_DATA_PLATFORM'),
    (1209, 'Apache Hadoop', 'DATA_AI_DATA_PLATFORM'),
    (1210, 'Apache Hive', 'DATA_AI_DATA_PLATFORM'),
    (1211, 'Trino', 'DATA_AI_DATA_PLATFORM'),
    (1212, 'ClickHouse', 'DATA_AI_DATA_PLATFORM'),
    (1213, 'DuckDB', 'DATA_AI_DATA_PLATFORM'),
    (1214, 'Teradata', 'DATA_AI_DATA_PLATFORM'),
    (1215, 'Treasure Data', 'DATA_AI_DATA_PLATFORM'),

    -- データ分析・AI / BI
    (1241, 'Tableau', 'DATA_AI_BI_TOOL'),
    (1242, 'Power BI', 'DATA_AI_BI_TOOL'),
    (1243, 'Looker', 'DATA_AI_BI_TOOL'),
    (1244, 'Looker Studio', 'DATA_AI_BI_TOOL'),
    (1245, 'Data Studio', 'DATA_AI_BI_TOOL'),
    (1246, 'Amazon QuickSight', 'DATA_AI_BI_TOOL'),
    (1247, 'AWS Quick Sight', 'DATA_AI_BI_TOOL'),
    (1248, 'Metabase', 'DATA_AI_BI_TOOL'),
    (1249, 'Redash', 'DATA_AI_BI_TOOL'),
    (1250, 'Apache Superset', 'DATA_AI_BI_TOOL'),
    (1251, 'Qlik Sense', 'DATA_AI_BI_TOOL'),
    (1252, 'Domo', 'DATA_AI_BI_TOOL'),
    (1253, 'MotionBoard', 'DATA_AI_BI_TOOL'),

    -- データ分析・AI / ETL・ワークフロー
    (1281, 'dbt', 'DATA_AI_ETL_TOOL'),
    (1282, 'Apache Airflow', 'DATA_AI_ETL_TOOL'),
    (1283, 'Dagster', 'DATA_AI_ETL_TOOL'),
    (1284, 'Prefect', 'DATA_AI_ETL_TOOL'),
    (1285, 'AWS Glue', 'DATA_AI_ETL_TOOL'),
    (1286, 'Google Cloud Dataflow', 'DATA_AI_ETL_TOOL'),
    (1287, 'Fivetran', 'DATA_AI_ETL_TOOL'),
    (1288, 'Embulk', 'DATA_AI_ETL_TOOL'),
    (1289, 'Digdag', 'DATA_AI_ETL_TOOL'),
    (1290, 'TROCCO', 'DATA_AI_ETL_TOOL'),
    (1291, 'Talend', 'DATA_AI_ETL_TOOL'),
    (1292, 'Apache Kafka', 'DATA_AI_ETL_TOOL'),
    (1293, 'ASTERIA Warp', 'DATA_AI_ETL_TOOL'),
    (1294, 'DataSpider Servista', 'DATA_AI_ETL_TOOL'),

    -- データ分析・AI / 機械学習
    (1321, 'PyTorch', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1322, 'TensorFlow', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1323, 'Keras', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1324, 'scikit-learn', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1325, 'XGBoost', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1326, 'LightGBM', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1327, 'MLflow', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1328, 'Kubeflow', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1329, 'Amazon SageMaker', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1330, 'Amazon SageMaker AI', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1331, 'Jupyter Notebook', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1332, 'Google Colab', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1333, 'SciPy', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1334, 'Matplotlib', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1335, 'SAS', 'DATA_AI_MACHINE_LEARNING_TOOL'),
    (1336, 'SPSS', 'DATA_AI_MACHINE_LEARNING_TOOL'),

    -- データ分析・AI / 生成AI開発
    (1361, 'OpenAI API', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1362, 'Claude API', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1363, 'Gemini API', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1364, 'Amazon Bedrock', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1365, 'Vertex AI', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1366, 'Gemini Enterprise Agent Platform', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1367, 'Azure OpenAI', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1368, 'LangChain', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1369, 'LangGraph', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1370, 'LlamaIndex', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1371, 'Dify', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1372, 'Hugging Face', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1373, 'Ollama', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1374, 'vLLM', 'DATA_AI_GENERATIVE_AI_TOOL'),
    (1375, 'Model Context Protocol (MCP)', 'DATA_AI_GENERATIVE_AI_TOOL'),

    -- 開発支援ツール / テスト管理・自動化
    (1401, 'TestRail', 'TOOLS_TEST_MANAGEMENT'),
    (1402, 'Qase', 'TOOLS_TEST_MANAGEMENT'),
    (1403, 'Zephyr', 'TOOLS_TEST_MANAGEMENT'),
    (1404, 'Xray', 'TOOLS_TEST_MANAGEMENT'),
    (1405, 'TestLink', 'TOOLS_TEST_MANAGEMENT'),
    (1406, 'Selenium', 'TOOLS_TEST_MANAGEMENT'),
    (1407, 'Appium', 'TOOLS_TEST_MANAGEMENT'),
    (1408, 'Playwright', 'TOOLS_TEST_MANAGEMENT'),
    (1409, 'Cypress', 'TOOLS_TEST_MANAGEMENT'),
    (1410, 'Autify', 'TOOLS_TEST_MANAGEMENT'),
    (1411, 'MagicPod', 'TOOLS_TEST_MANAGEMENT'),
    (1412, 'mabl', 'TOOLS_TEST_MANAGEMENT'),
    (1413, 'Katalon', 'TOOLS_TEST_MANAGEMENT'),
    (1414, 'Robot Framework', 'TOOLS_TEST_MANAGEMENT'),
    (1415, 'Cucumber', 'TOOLS_TEST_MANAGEMENT'),
    (1416, 'BrowserStack', 'TOOLS_TEST_MANAGEMENT'),
    (1417, 'Apache JMeter', 'TOOLS_TEST_MANAGEMENT'),
    (1418, 'k6', 'TOOLS_TEST_MANAGEMENT'),
    (1419, 'Gatling', 'TOOLS_TEST_MANAGEMENT'),
    (1420, 'Locust', 'TOOLS_TEST_MANAGEMENT'),

    -- 開発支援ツール / AIツール
    (1441, 'GitHub Copilot', 'TOOLS_AI'),
    (1442, 'Claude', 'TOOLS_AI'),
    (1443, 'Claude Code', 'TOOLS_AI'),
    (1444, 'ChatGPT', 'TOOLS_AI'),
    (1445, 'Codex', 'TOOLS_AI'),
    (1446, 'Gemini', 'TOOLS_AI'),
    (1447, 'Gemini CLI', 'TOOLS_AI'),
    (1448, 'Microsoft Copilot', 'TOOLS_AI'),
    (1449, 'Cursor', 'TOOLS_AI'),
    (1450, 'Grok Build', 'TOOLS_AI'),
    (1451, 'Windsurf', 'TOOLS_AI'),
    (1452, 'Devin Desktop', 'TOOLS_AI'),
    (1453, 'Cline', 'TOOLS_AI'),
    (1454, 'Devin', 'TOOLS_AI'),
    (1455, 'Kiro', 'TOOLS_AI'),
    (1456, 'Amazon Q Developer', 'TOOLS_AI'),
    (1457, 'JetBrains AI Assistant', 'TOOLS_AI'),
    (1458, 'NotebookLM', 'TOOLS_AI'),
    (1459, 'Perplexity', 'TOOLS_AI'),
    (1460, 'v0', 'TOOLS_AI'),

    -- 開発支援ツール / デザイン
    (1481, 'Adobe After Effects', 'TOOLS_DESIGN'),
    (1482, 'Adobe Premiere Pro', 'TOOLS_DESIGN'),
    (1483, 'Adobe Premiere', 'TOOLS_DESIGN'),
    (1484, 'DaVinci Resolve', 'TOOLS_DESIGN'),
    (1485, 'Final Cut Pro', 'TOOLS_DESIGN'),
    (1486, 'Blender', 'TOOLS_DESIGN'),
    (1487, 'Cinema 4D', 'TOOLS_DESIGN'),
    (1488, 'Adobe InDesign', 'TOOLS_DESIGN'),
    (1489, 'Canva', 'TOOLS_DESIGN'),
    (1490, 'Framer', 'TOOLS_DESIGN');

INSERT INTO certification_mst (id, name) VALUES
    -- JSTQB。日本で試験が実施されている資格だけを候補にする
    (2401, 'JSTQB認定テスト技術者資格 Foundation Level'),
    (2402, 'JSTQB認定テスト技術者資格 Advanced Level テストマネジメント'),
    (2403, 'JSTQB認定テスト技術者資格 Advanced Level テストアナリスト'),
    (2404, 'JSTQB認定テスト技術者資格 自動車ソフトウェアテスト担当者'),

    -- Cisco
    (2501, 'CCNA'),
    (2502, 'CCNA Cybersecurity'),
    (2503, 'CCNA Automation'),
    (2504, 'CCST Networking'),
    (2505, 'CCNP Enterprise'),
    (2506, 'CCNP Security'),
    (2507, 'CCNP Data Center'),
    (2508, 'CCNP Service Provider'),
    (2509, 'CCNP Collaboration'),
    (2510, 'CCIE Enterprise Infrastructure'),
    (2511, 'CCIE Security'),
    (2512, 'CCIE Data Center'),
    (2513, 'CCIE Service Provider'),

    -- VMware
    (2601, 'VMware Certified Professional - Data Center Virtualization'),
    (2602, 'VMware Certified Professional - VMware Cloud Foundation Administrator');
