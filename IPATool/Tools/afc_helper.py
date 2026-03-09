#!/usr/bin/env python3
"""
AFC (Apple File Conduit) 辅助脚本
用于通过 pymobiledevice3 访问 iOS 设备文件系统

命令：
  list <udid> <path>          - 列出目录内容（JSON 格式）
  download <udid> <src> <dst> - 下载文件
  upload <udid> <src> <dst>   - 上传文件
  delete <udid> <path>        - 删除文件或目录
  mkdir <udid> <path>         - 创建目录
  info <udid> <path>          - 获取文件/目录信息
  stat <udid>                 - 获取设备存储信息

输出：JSON 格式
"""

import sys
import json
import os
from datetime import datetime

def format_error(message):
    """格式化错误输出"""
    return json.dumps({"success": False, "error": str(message)})

def format_success(data=None):
    """格式化成功输出"""
    result = {"success": True}
    if data is not None:
        result["data"] = data
    return json.dumps(result)

try:
    from pymobiledevice3.lockdown import create_using_usbmux
    from pymobiledevice3.services.afc import AfcService
    from pymobiledevice3.exceptions import PyMobileDevice3Exception
except ImportError as e:
    print(format_error(f"pymobiledevice3 未安装: {e}"))
    sys.exit(1)

def get_afc_service(udid):
    """获取 AFC 服务连接"""
    try:
        lockdown = create_using_usbmux(serial=udid)
        return AfcService(lockdown=lockdown)
    except Exception as e:
        raise Exception(f"无法连接设备: {e}")

def list_directory(udid, path):
    """列出目录内容"""
    try:
        afc = get_afc_service(udid)
        
        # 确保路径格式正确
        if not path:
            path = "/"
        if not path.startswith("/"):
            path = "/" + path
            
        entries = []
        try:
            items = afc.listdir(path)
        except Exception as e:
            return format_error(f"无法读取目录 {path}: {e}")
        
        for item in items:
            if item in [".", ".."]:
                continue
                
            item_path = os.path.join(path, item) if path != "/" else f"/{item}"
            try:
                info = afc.stat(item_path)
                is_directory = info.get("st_ifmt", "") == "S_IFDIR"
                size = int(info.get("st_size", 0))
                mtime = info.get("st_mtime", 0)
                
                # 转换时间戳
                try:
                    if isinstance(mtime, (int, float)) and mtime > 0:
                        mod_date = datetime.fromtimestamp(float(mtime) / 1e9).isoformat()
                    else:
                        mod_date = datetime.now().isoformat()
                except:
                    mod_date = datetime.now().isoformat()
                
                entries.append({
                    "name": item,
                    "path": item_path,
                    "isDirectory": is_directory,
                    "size": size,
                    "modificationDate": mod_date
                })
            except Exception as e:
                # 忽略无法获取信息的文件
                entries.append({
                    "name": item,
                    "path": item_path,
                    "isDirectory": False,
                    "size": 0,
                    "modificationDate": datetime.now().isoformat()
                })
        
        # 排序：目录优先，然后按名称
        entries.sort(key=lambda x: (not x["isDirectory"], x["name"].lower()))
        
        return format_success(entries)
    except Exception as e:
        return format_error(str(e))

def download_file(udid, src_path, dst_path):
    """下载文件"""
    try:
        afc = get_afc_service(udid)
        
        # 读取文件内容
        content = afc.get_file_contents(src_path)
        
        # 写入本地文件
        with open(dst_path, 'wb') as f:
            f.write(content)
        
        return format_success({"downloaded": src_path, "size": len(content)})
    except Exception as e:
        return format_error(f"下载失败: {e}")

def upload_file(udid, src_path, dst_path):
    """上传文件"""
    try:
        afc = get_afc_service(udid)
        
        # 读取本地文件
        with open(src_path, 'rb') as f:
            content = f.read()
        
        # 写入设备
        afc.set_file_contents(dst_path, content)
        
        return format_success({"uploaded": dst_path, "size": len(content)})
    except Exception as e:
        return format_error(f"上传失败: {e}")

def delete_path(udid, path):
    """删除文件或目录"""
    try:
        afc = get_afc_service(udid)
        
        # 检查是否是目录
        try:
            info = afc.stat(path)
            is_dir = info.get("st_ifmt", "") == "S_IFDIR"
        except:
            is_dir = False
        
        if is_dir:
            # 递归删除目录
            delete_directory_recursive(afc, path)
        else:
            afc.rm(path)
        
        return format_success({"deleted": path})
    except Exception as e:
        return format_error(f"删除失败: {e}")

def delete_directory_recursive(afc, path):
    """递归删除目录"""
    try:
        items = afc.listdir(path)
        for item in items:
            if item in [".", ".."]:
                continue
            item_path = os.path.join(path, item) if path != "/" else f"/{item}"
            try:
                info = afc.stat(item_path)
                if info.get("st_ifmt", "") == "S_IFDIR":
                    delete_directory_recursive(afc, item_path)
                else:
                    afc.rm(item_path)
            except:
                try:
                    afc.rm(item_path)
                except:
                    pass
    except:
        pass
    
    try:
        afc.rmdir(path)
    except:
        pass

def make_directory(udid, path):
    """创建目录"""
    try:
        afc = get_afc_service(udid)
        afc.makedirs(path)
        return format_success({"created": path})
    except Exception as e:
        return format_error(f"创建目录失败: {e}")

def get_file_info(udid, path):
    """获取文件信息"""
    try:
        afc = get_afc_service(udid)
        info = afc.stat(path)
        
        is_directory = info.get("st_ifmt", "") == "S_IFDIR"
        size = int(info.get("st_size", 0))
        mtime = info.get("st_mtime", 0)
        
        try:
            if isinstance(mtime, (int, float)) and mtime > 0:
                mod_date = datetime.fromtimestamp(float(mtime) / 1e9).isoformat()
            else:
                mod_date = datetime.now().isoformat()
        except:
            mod_date = datetime.now().isoformat()
        
        return format_success({
            "path": path,
            "isDirectory": is_directory,
            "size": size,
            "modificationDate": mod_date,
            "raw": {k: str(v) for k, v in info.items()}
        })
    except Exception as e:
        return format_error(f"获取信息失败: {e}")

def get_device_storage(udid):
    """获取设备存储信息"""
    try:
        afc = get_afc_service(udid)
        info = afc.get_device_info()
        
        total_bytes = int(info.get("FSTotalBytes", 0))
        free_bytes = int(info.get("FSFreeBytes", 0))
        used_bytes = total_bytes - free_bytes
        
        return format_success({
            "totalBytes": total_bytes,
            "freeBytes": free_bytes,
            "usedBytes": used_bytes,
            "model": info.get("Model", "Unknown"),
            "raw": {k: str(v) for k, v in info.items()}
        })
    except Exception as e:
        return format_error(f"获取存储信息失败: {e}")

def get_installed_apps(udid):
    """获取已安装应用列表（包含图标）"""
    import sys
    # 输出调试信息到 stderr，这样不会影响 JSON 输出
    def debug_print(msg):
        print(f"[DEBUG] {msg}", file=sys.stderr, flush=True)
    
    try:
        import base64
        import traceback
        
        debug_print(f"开始获取应用列表，UDID: {udid}")
        
        from pymobiledevice3.services.installation_proxy import InstallationProxyService
        debug_print("InstallationProxyService 已导入")
        
        # 尝试连接设备
        try:
            debug_print("正在连接设备...")
            lockdown = create_using_usbmux(serial=udid)
            debug_print("设备连接成功")
        except Exception as conn_err:
            debug_print(f"设备连接失败: {conn_err}")
            return format_error(f"无法连接设备: {conn_err}")
        
        # 创建安装代理服务
        try:
            debug_print("正在创建安装代理服务...")
            service = InstallationProxyService(lockdown=lockdown)
            debug_print("安装代理服务创建成功")
        except Exception as svc_err:
            debug_print(f"安装代理服务创建失败: {svc_err}")
            return format_error(f"无法创建安装代理服务: {svc_err}")
        
        # 获取用户应用列表
        try:
            debug_print("正在获取用户应用列表...")
            # pymobiledevice3 7.x API: application_type='User' 而不是 app_types=['User']
            apps = service.get_apps(application_type='User')
            debug_print(f"获取到 {len(apps)} 个应用")
        except Exception as apps_err:
            debug_print(f"获取应用列表失败: {apps_err}")
            return format_error(f"无法获取应用列表: {apps_err}")
        
        # 尝试使用 SpringBoardServicesService 获取图标
        springboard_service = None
        springboard_error = None
        try:
            debug_print("正在创建 SpringBoardServicesService...")
            from pymobiledevice3.services.springboard import SpringBoardServicesService
            springboard_service = SpringBoardServicesService(lockdown=lockdown)
            debug_print("SpringBoardServicesService 创建成功")
        except Exception as e:
            # 如果无法创建 springboard 服务，记录错误但继续
            springboard_error = str(e)
            debug_print(f"SpringBoardServicesService 创建失败: {e}")
        
        result = []
        icon_success_count = 0
        icon_fail_count = 0
        
        app_count = 0
        total_apps = len(apps)
        
        for bundle_id, app_info in apps.items():
            app_count += 1
            display_name = app_info.get("CFBundleDisplayName") or app_info.get("CFBundleName") or bundle_id
            
            if app_count <= 5 or app_count % 10 == 0:
                debug_print(f"处理应用 {app_count}/{total_apps}: {display_name}")
            
            app_data = {
                "bundleId": bundle_id,
                "displayName": display_name,
                "version": app_info.get("CFBundleShortVersionString") or app_info.get("CFBundleVersion") or "N/A",
                "iconBase64": None
            }
            
            # 使用 SpringboardServicesService 获取图标
            if springboard_service:
                try:
                    icon_data = springboard_service.get_icon_pngdata(bundle_id)
                    if icon_data and len(icon_data) > 0:
                        app_data["iconBase64"] = base64.b64encode(icon_data).decode('utf-8')
                        icon_success_count += 1
                    else:
                        icon_fail_count += 1
                except Exception as icon_error:
                    # 忽略图标获取失败
                    icon_fail_count += 1
                    if app_count <= 3:
                        debug_print(f"获取图标失败 ({bundle_id}): {icon_error}")
            
            result.append(app_data)
        
        debug_print(f"所有应用处理完成，共 {len(result)} 个")
        
        # 按名称排序
        result.sort(key=lambda x: x["displayName"].lower())
        
        # 添加调试信息
        debug_info = {
            "totalApps": len(result),
            "iconSuccessCount": icon_success_count,
            "iconFailCount": icon_fail_count,
            "springboardAvailable": springboard_service is not None,
            "springboardError": springboard_error
        }
        
        debug_print(f"返回结果: {len(result)} 个应用, {icon_success_count} 个图标成功")
        
        return json.dumps({
            "success": True,
            "data": result,
            "debug": debug_info
        })
    except Exception as e:
        import traceback
        debug_print(f"异常: {e}")
        return format_error(f"获取应用列表失败: {e}\n{traceback.format_exc()}")

def main():
    if len(sys.argv) < 2:
        print(format_error("用法: afc_helper.py <command> [args...]"))
        sys.exit(1)
    
    command = sys.argv[1]
    
    try:
        if command == "list":
            if len(sys.argv) < 4:
                print(format_error("用法: afc_helper.py list <udid> <path>"))
                sys.exit(1)
            udid = sys.argv[2]
            path = sys.argv[3] if len(sys.argv) > 3 else "/"
            print(list_directory(udid, path))
            
        elif command == "download":
            if len(sys.argv) < 5:
                print(format_error("用法: afc_helper.py download <udid> <src> <dst>"))
                sys.exit(1)
            udid = sys.argv[2]
            src = sys.argv[3]
            dst = sys.argv[4]
            print(download_file(udid, src, dst))
            
        elif command == "upload":
            if len(sys.argv) < 5:
                print(format_error("用法: afc_helper.py upload <udid> <src> <dst>"))
                sys.exit(1)
            udid = sys.argv[2]
            src = sys.argv[3]
            dst = sys.argv[4]
            print(upload_file(udid, src, dst))
            
        elif command == "delete":
            if len(sys.argv) < 4:
                print(format_error("用法: afc_helper.py delete <udid> <path>"))
                sys.exit(1)
            udid = sys.argv[2]
            path = sys.argv[3]
            print(delete_path(udid, path))
            
        elif command == "mkdir":
            if len(sys.argv) < 4:
                print(format_error("用法: afc_helper.py mkdir <udid> <path>"))
                sys.exit(1)
            udid = sys.argv[2]
            path = sys.argv[3]
            print(make_directory(udid, path))
            
        elif command == "info":
            if len(sys.argv) < 4:
                print(format_error("用法: afc_helper.py info <udid> <path>"))
                sys.exit(1)
            udid = sys.argv[2]
            path = sys.argv[3]
            print(get_file_info(udid, path))
            
        elif command == "stat":
            if len(sys.argv) < 3:
                print(format_error("用法: afc_helper.py stat <udid>"))
                sys.exit(1)
            udid = sys.argv[2]
            print(get_device_storage(udid))
            
        elif command == "apps":
            # 获取已安装应用列表（包含图标）
            if len(sys.argv) < 3:
                print(format_error("用法: afc_helper.py apps <udid>"))
                sys.exit(1)
            udid = sys.argv[2]
            print(get_installed_apps(udid))
            
        elif command == "check":
            # 检查 pymobiledevice3 是否可用
            print(format_success({"version": "1.0", "pymobiledevice3": "available"}))
            
        else:
            print(format_error(f"未知命令: {command}"))
            sys.exit(1)
            
    except Exception as e:
        print(format_error(str(e)))
        sys.exit(1)

if __name__ == "__main__":
    main()
