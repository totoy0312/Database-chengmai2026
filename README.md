# 城脉·智枢 —— 城市道路工程时空协同与风险决策平台

《数据库系统设计》课程设计。业务主线：城市道路工程，关联地下管线，做**时空冲突识别 + 多方协同 + 审批管控 + 恢复验收 + 历史追溯**。

## 目录结构

```
城脉智枢/
├── README.md                  ← 你在这里
├── docs/
│   ├── 01_表清单_v1.md         ← 锁定 28 表 + 设计决策
│   ├── 02_关系模式.md          ← 教材记法关系模式 + 3NF + 完整性
│   └── 03_ER图.md             ← Mermaid ER 图（mermaid.live 可导出）
├── sql/
│   ├── 01_schema.sql           ← 建表 DDL（28 表 + PostGIS + 索引 + 约束）
│   ├── 02_mock_data.sql        ← 演示数据（模拟规则）
│   └── 03_verify.sql           ← 冒烟测试（验证建表与空间查询）
└── _原始材料/
    ├── 申报（修改版）.docx        ← 权威设计文档
    ├── 数据库表结构草案_旧版14表.docx
    └── ER图_旧版*.png           ← 旧版 14 表 ER，已废弃仅留档
```

## 快速跑起来（PostgreSQL + PostGIS）

**方式 A：Docker（推荐，最快）**

```bash
docker run --name chengmai-db -e POSTGRES_PASSWORD=postgres \
  -e POSTGRES_DB=chengmai -p 5432:5432 -d postgis/postgis:16-3.4

# 建表 + 导数据 + 冒烟测试
docker exec -i chengmai-db psql -U postgres -d chengmai < sql/01_schema.sql
docker exec -i chengmai-db psql -U postgres -d chengmai < sql/02_mock_data.sql
docker exec -i chengmai-db psql -U postgres -d chengmai < sql/03_verify.sql
```

**方式 B：本机 Homebrew**

```bash
brew install postgresql@16 postgis
createdb chengmai
psql -d chengmai -c 'CREATE EXTENSION postgis;'
psql -d chengmai -f sql/01_schema.sql -f sql/02_mock_data.sql -f sql/03_verify.sql
```

> 建表脚本开头已含 `CREATE EXTENSION IF NOT EXISTS postgis;`，可自动装扩展。

## 交付进度

| 阶段 | 内容 | 状态 |
|------|------|------|
| 第 1 周 | 表清单 + ER + 关系模式 + 建表 SQL + 演示数据 | ✅ 已完成 |
| 第 2 周 | 六类冲突查询 + 关键事务 + 多跳关联 + 测试用例 | ✅ 已完成 |
| 第 3 周 | Spring Boot 后端 + Vue/Leaflet 前端原型 | ✅ 已完成（全栈跑通） |
| 第 4 周 | 报告 + PPT + 汇报演练 | ⬜ 待做 |

## 启动全栈（后端 + 前端）

```bash
# 1) 数据库（若没在跑）
brew services start postgresql@17

# 2) 后端（Java 21）
export JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home
cd backend && java -jar target/chengmai-backend-0.0.1-SNAPSHOT.jar   # 端口 8080

# 3) 前端（另开一个终端）
cd frontend && npm run dev                                        # 端口 5173
```

浏览器打开 **http://localhost:5173**，登录：`zhangsan / 123456`（或 lisi / zhaoliu，密码均 123456）。

## 关键约定（写报告记得引用）

- 空间统一 SRID=4326，**米级距离用 `::geography`**，不直接拿经纬度差当米。
- 六类冲突 C1–C6：空间相交 / 安全距离 / 跨项目时间 / 交通影响 / 敏感场所 / 重复开挖。
- 所有阈值是**模拟规则**，演示时明确标注，不冒充真实工程标准。
- 28 张表 = 核心 25 + 交通影响 2（traffic_impact_assessment / traffic_control_plan）+ 道路恢复 1（road_restoration，补全闭环并支撑 C6）。
